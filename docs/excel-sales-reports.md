# Excel sales reports

Only direct requests in Excel AI Chat create report snapshots. A normal scan still creates the data quality report. Request one report per message.

- Create a business dashboard by region
- Generate a business dashboard
- Analyze monthly sales trends
- Show quarterly revenue trends

The dashboard shows sales, included rows, mean per row and the ten highest sales totals in each selected grouping. Without a grouping it uses up to two available dimensions. The trend view shows total sales and changes from the immediately preceding period. Missing intervals and undefined changes remain blank. Dates use Excel 1900 serials or ISO calendar dates. Weeks start Monday. Totals include all valid rows, including returns and partial periods. Filter the source range first for other restrictions. Use a single numeric sales measure and one currency.

The pane trains two small intent classifiers on built-in synthetic commands. An explicit grammar restricts writes. Data aggregation and editable Excel charts stay local. Worksheet creation requires the existing online authorization check. The report is a snapshot, so request a new sheet after changing data.
