// Only aggregated, local report values enter this writer.
(function () {
  'use strict';
  const literal = v => typeof v === 'string' && /^\s*[=+\-@]/.test(v) ? "'" + v : v;
  function band(range, background, size = 11) {
    range.format.fill.color = background;
    range.format.font.color = '#FFFFFF';
    range.format.font.bold = true;
    range.format.font.size = size;
    range.format.rowHeight = size + 13;
  }
  window.writeLocalSalesReport = async function (json) {
    const report = JSON.parse(json);
    const trend = report.kind === 'trend';
    if ((!trend && report.kind !== 'dashboard') || !report.tables.length ||
        !await window.insightflowRequireMutationAuthorization(null, 'worksheet.create')) {
      return JSON.stringify({success:false});
    }
    await window.waitForOfficeReady();
    const result = await Excel.run(async context => {
      const sheets = context.workbook.worksheets;
      sheets.load('items/name');
      await context.sync();
      const base = trend ? 'Sales_Trends' : 'Business_Dashboard';
      const taken = new Set(sheets.items.map(s => s.name.toLowerCase()));
      let name = base;
      for (let i = 2; taken.has(name.toLowerCase()); i++) name = base + '_' + i;
      const sheet = sheets.add(name);
      const range = a => sheet.getRange(a);
      const title = range('A1:K1');
      title.merge();
      range('A1').values = [[trend ? 'Sales trends' : 'Business dashboard']];
      band(title, '#12263F', 18);
      range('A2:K2').merge();
      range('A2').values = [['Source measure: ' + report.measure + '   |   ' +
        report.skipped + ' excluded rows   |   Snapshot of scanned data']];
      range('A2:K2').format.fill.color = '#E6F1F4';
      range('A4:C5').values = [
        ['Sales ' + report.currency, 'Included rows', 'Mean per row'],
        [report.total,report.used,report.total/report.used]
      ];
      band(range('A4:C4'), '#09665E');
      range('A5:C5').format.font.bold = true;
      range('A5:C5').numberFormat = [['#,##0.00','#,##0','#,##0.00']];
      range('A5:C5').format.rowHeight = 23;
      range('A1:A5').format.columnWidth = 160;
      range('B1:C5').format.columnWidth = 108;
      range('D1:D5').format.columnWidth = 16;
      range('E1:K5').format.columnWidth = 65;
      const charts = [];
      for (const [index, table] of report.tables.entries()) {
        const start = 7 + index * 17;
        const last = start + table.rows.length;
        const head = range('A' + start + ':C' + start);
        head.values = [[table.heading,'Sales',trend ? 'Change %' : 'Share %']];
        band(head,'#204668');
        const body = range('A' + (start+1) + ':C' + last);
        body.numberFormat = table.rows.map(() => ['@','#,##0.00','0.0%;[Red](0.0%);0.0%']);
        body.values = table.rows.map(([key, value, delta]) =>
          [literal(key),value ?? '',trend ? (delta ?? '') : (report.total ? value/report.total : '')]);
        for (let i = 0; i < Math.min(table.rows.length, 12); i += 2) {
          body.getRow(i).format.fill.color = '#EAF3F6';
        }
        charts.push({start,last,heading:table.heading});
      }
      sheet.activate();
      await context.sync();
      let note = '';
      try {
        for (const {start,last,heading} of charts) {
          const chart = sheet.charts.add(trend ? 'LineMarkers' : 'ColumnClustered',
            range('A' + start + ':B' + last),'Columns');
          chart.title.text = heading;
          chart.legend.visible = false;
          chart.setPosition('E' + start,'K' + (start+15));
        }
        await context.sync();
      } catch (_) {
        note = ' The tables are ready, but Excel could not draw all charts.';
      }
      return {success:true,sheet:name,note};
    });
    return JSON.stringify(result);
  };
})();
