"""Closed grammar for explicit grouped questions on authorized dataframes."""
import re
from decimal import Decimal

import duckdb

from common.response_envelope import smart_query_envelope


class InvalidCondition(ValueError):
    pass


def identifier(name):
    return '"' + name.replace('"', '""') + '"'


class Predicate:
    """Recursive descent. Only validated column names and fixed tokens enter SQL."""

    def __init__(self, source, columns):
        self.source = source.strip()
        self.columns = columns
        self.params = []
        self.pos = 0

    def accept(self, pattern):
        match = re.compile(pattern, re.I).match(self.source, self.pos)
        if match:
            self.pos = match.end()
            while self.pos < len(self.source) and self.source[self.pos].isspace():
                self.pos += 1
            return match.group()

    def parse(self):
        if len(self.source) > 4096:
            raise InvalidCondition
        expression = self.disjunction(0)
        if self.pos != len(self.source):
            raise InvalidCondition
        return expression

    def disjunction(self, depth):
        terms = [self.conjunction(depth)]
        while self.accept(r"OR\b"):
            terms.append(self.conjunction(depth))
        return "(" + " OR ".join(terms) + ")"

    def conjunction(self, depth):
        terms = [self.atom(depth)]
        while self.accept(r"AND\b"):
            terms.append(self.atom(depth))
        return "(" + " AND ".join(terms) + ")"

    def atom(self, depth):
        if depth > 16 or len(self.params) >= 64:
            raise InvalidCondition
        if self.accept(r"\("):
            nested = self.disjunction(depth + 1)
            if not self.accept(r"\)"):
                raise InvalidCondition
            return nested
        name = self.accept(r"[\w ][\w ]*?(?=\s*(?:[<>=!]|\bin\b))")
        if not name or name.strip().casefold() not in self.columns:
            raise InvalidCondition
        column = identifier(self.columns[name.strip().casefold()])
        op = self.accept(r">=|<=|!=|<>|=|>|<|IN\b")
        if not op:
            raise InvalidCondition
        if op.upper() == "IN":
            if not self.accept(r"\("):
                raise InvalidCondition
            placeholders = [self.value()]
            while self.accept(","):
                placeholders.append(self.value())
            if not self.accept(r"\)"):
                raise InvalidCondition
            return f"{column} IN ({', '.join(placeholders)})"
        return f"{column} {op} {self.value()}"

    def value(self):
        if len(self.params) >= 64:
            raise InvalidCondition
        raw = self.accept(r"""'(?:[^']|'')*'|"(?:[^"]|"")*"|[+-]?\d+(?:\.\d+)?\b|[\w-]+""")
        if not raw or raw.upper() in {"AND", "OR", "NULL"}:
            raise InvalidCondition
        if raw[0] in "'\"":
            value = raw[1:-1].replace(raw[0]*2, raw[0])
        elif re.fullmatch(r"[+-]?\d+(?:\.\d+)?", raw):
            if len(raw) > 38:
                raise InvalidCondition
            value = Decimal(raw)
        else:
            value = raw
        self.params.append(value)
        return "?"


FUNCTIONS = {"total": "SUM", "sum": "SUM", "average": "AVG", "avg": "AVG",
             "min": "MIN", "max": "MAX", "count": "COUNT", "count distinct": "COUNT"}
METRIC = r"(count distinct|count|total|sum|average|avg|min|max)\s+(.+?)"


def grouped_query(text, df):
    """Return None for other intents so normal routing remains available."""
    head, *conditions = re.split(r"\s+where\s+", text.strip().rstrip("?"), maxsplit=1, flags=re.I)
    columns = {str(c).casefold(): str(c) for c in df.columns}
    if len(columns) != len(df.columns):
        return None
    if conditions and re.fullmatch(r"(?:show|list|filter|display)(?: me)? (?:rows|records)", head, re.I):
        return execute(df, columns, "SELECT * FROM data", conditions, "", "Matching rows.")
    if conditions and re.fullmatch(r"(?:count|how many) (?:rows|records)", head, re.I):
        return execute(df, columns, 'SELECT COUNT(*) AS "Count" FROM data', conditions, "",
                       "Count of matching rows.")
    match = re.fullmatch(METRIC + r"\s+by\s+(.+)", head, re.I)
    limit = None
    if match:
        func, measure, group = match.groups()
    else:
        match = re.fullmatch(r"top\s+([1-9]\d{0,3})\s+(.+?)\s+by\s+" + METRIC, head, re.I)
        if not match:
            return None
        limit, group, func, measure = match.groups()
    measure, group = columns.get(measure.casefold()), columns.get(group.casefold())
    if not measure or not group:
        return None
    func = func.lower()
    group_sql = identifier(group)
    distinct = "DISTINCT " if func == "count distinct" else ""
    label = f"{func.title()} {measure}"
    sql = (f"SELECT {group_sql}, {FUNCTIONS[func]}({distinct}{identifier(measure)}) "
           f"AS {identifier(label)} FROM data")
    suffix = " GROUP BY 1 ORDER BY 2 DESC, 1 ASC"
    if limit:
        suffix += f" LIMIT {int(limit)}"
    return execute(df, columns, sql, conditions, suffix, f"{label} by {group}.")


def execute(df, columns, sql, conditions, suffix, message):
    params = []
    try:
        if conditions:
            predicate = Predicate(conditions[0], columns)
            sql += " WHERE " + predicate.parse()
            params = predicate.params
        sql += suffix
        with duckdb.connect(":memory:", config={"threads": 2}) as con:
            con.register("data", df)
            result = con.execute(sql, params)
            names = [desc[0] for desc in result.description]
            rows = [dict(zip(names, row)) for row in result.fetchall()]
    except (InvalidCondition, duckdb.Error):
        # Preserve the natural-language path for non-Boolean phrases.
        if conditions and re.search(r"\b(?:and|or|in)\b|[<>=()!]", conditions[0], re.I):
            return clarification()
        return None
    return smart_query_envelope(
        success=True, route="sql", confidence=1.0, message=message,
        result={"columns": names, "rows": rows, "row_count": len(rows)},
        sql=sql, metadata={"planner": "explicit_grouped"},
    )


def clarification():
    message = ("I couldn't verify the filter grouping. Use exact column names, "
               "quote text values and group comparisons with parentheses, AND or OR.")
    return smart_query_envelope(success=False, route="sql", message=message,
                                errors=[{"error_type": "INVALID_CONDITION", "message": message}])
