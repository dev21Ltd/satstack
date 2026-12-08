import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:csv/csv.dart';

import 'constants.dart';
import 'models.dart';
import 'portfolio_math.dart';

/// Result of reading a Coinbase, Binance, or Kraken trade file.
class ExchangeParse {
  final List<ExchangeTrade> trades;
  final int rowsLeftOut;

  const ExchangeParse({required this.trades, required this.rowsLeftOut});
}

class ExchangeTrade {
  final DateTime date;
  final double amountBtc;
  final double pricePerBtc;
  final Currency currency;
  final bool isSale;

  const ExchangeTrade({
    required this.date,
    required this.amountBtc,
    required this.pricePerBtc,
    required this.currency,
    required this.isSale,
  });
}

class ExchangeMergeResult {
  final List<Purchase> purchases;
  final List<Sale> sales;
  final int purchasesAdded;
  final int salesAdded;
  final int rowsLeftOut;

  const ExchangeMergeResult({
    required this.purchases,
    required this.sales,
    required this.purchasesAdded,
    required this.salesAdded,
    required this.rowsLeftOut,
  });
}

/// How a finished import should be described. Exchange files add to the book.
/// SatStack CSV and JSON still replace it.
class DataImportResult {
  final bool exchangeMerge;
  final int purchasesAdded;
  final int salesAdded;
  final int rowsLeftOut;

  const DataImportResult.replaced()
      : exchangeMerge = false,
        purchasesAdded = 0,
        salesAdded = 0,
        rowsLeftOut = 0;

  const DataImportResult.exchange({
    required this.purchasesAdded,
    required this.salesAdded,
    required this.rowsLeftOut,
  }) : exchangeMerge = true;

  String get message {
    String n(int count, String one, String many) =>
        '$count ${count == 1 ? one : many}';
    return 'Added ${n(purchasesAdded, 'purchase', 'purchases')} and '
        '${n(salesAdded, 'sale', 'sales')}. '
        '${n(rowsLeftOut, 'row', 'rows')} left out.';
  }
}

/// A message when the file is an exchange download that is not the trade
/// export. Null for SatStack's own CSV and for anything else the old importer
/// already accepts. The book must not be replaced from these files.
String? exchangeCsvRejection(String csvString) {
  if (parseExchangeCsv(csvString) != null) return null;
  final rows = _decodeRows(csvString);
  for (final row in rows.take(30)) {
    final headers = row.map(_norm).toList();
    final joined = headers.join(' ');
    final ledgers = headers.contains('aclass') || headers.contains('refid');
    final assetHistory = headers.contains('operation') && headers.contains('coin') && !headers.contains('pair');
    final gainLoss = joined.contains('cost basis');
    if (ledgers || assetHistory || gainLoss || joined.contains('kraken')) {
      return 'That file is not a trade export. Use the Coinbase transactions CSV, Binance spot trade history, or the Kraken trades file. The book was not changed.';
    }
  }
  return null;
}

/// Null when the file is not a Coinbase, Binance, or Kraken trade export.
/// SatStack's own CSV returns null so the existing importer still owns it.
ExchangeParse? parseExchangeCsv(String csvString) {
  final rows = _decodeRows(csvString);
  if (rows.isEmpty) return null;
  for (var i = 0; i < rows.length && i < 30; i++) {
    final headers = rows[i].map(_norm).toList();
    if (_isCoinbaseHeader(headers)) {
      return _parseCoinbase(headers, rows.sublist(i + 1));
    }
    if (_isKrakenHeader(headers)) {
      return _parseKraken(headers, rows.sublist(i + 1));
    }
    if (_isBinanceHeader(headers)) {
      return _parseBinance(headers, rows.sublist(i + 1));
    }
  }
  return null;
}

/// CSV text from a Binance-style ZIP. Prefers a trade export when the ZIP
/// holds more than one CSV. Returns null when the ZIP has no single CSV to use.
String? csvTextFromZip(List<int> bytes) {
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    return null;
  }
  final csvs = <String>[];
  for (final file in archive) {
    if (!file.isFile) continue;
    if (!file.name.toLowerCase().endsWith('.csv')) continue;
    final data = file.content;
    if (data is! List<int> || data.isEmpty) continue;
    csvs.add(utf8.decode(data, allowMalformed: true));
  }
  if (csvs.isEmpty) return null;
  for (final csv in csvs) {
    if (parseExchangeCsv(csv) != null) return csv;
  }
  if (csvs.length == 1) return csvs.first;
  return null;
}

ExchangeMergeResult mergeExchangeTrades({
  required List<Purchase> purchases,
  required List<Sale> sales,
  required ExchangeParse parsed,
}) {
  final seen = <String>{
    for (final purchase in purchases)
      _tradeKey(purchase.date, purchase.amountBTC, purchase.pricePerBTC, purchase.cashCurrency, false),
    for (final sale in sales)
      _tradeKey(sale.date, sale.amountBTC, sale.price, sale.originalCurrency, true),
  };
  final nextPurchases = [...purchases];
  final nextSales = [...sales];
  var purchasesAdded = 0;
  var salesAdded = 0;
  var leftOut = parsed.rowsLeftOut;
  var seq = 0;

  final buys = <ExchangeTrade>[];
  final sells = <ExchangeTrade>[];
  for (final trade in parsed.trades) {
    if (trade.isSale) {
      sells.add(trade);
    } else {
      buys.add(trade);
    }
  }

  for (final trade in buys) {
    final key = _tradeKey(trade.date, trade.amountBtc, trade.pricePerBtc, trade.currency, false);
    if (!seen.add(key)) {
      leftOut++;
      continue;
    }
    nextPurchases.add(Purchase(
      id: 'ex-p-${trade.date.millisecondsSinceEpoch}-${seq++}',
      date: trade.date,
      amountBTC: trade.amountBtc,
      pricePerBTC: trade.pricePerBtc,
      cashCurrency: trade.currency,
    ));
    purchasesAdded++;
  }

  final orderedSells = sells.asMap().entries.toList()
    ..sort((a, b) {
      final byDay = DateTime(a.value.date.year, a.value.date.month, a.value.date.day)
          .compareTo(DateTime(b.value.date.year, b.value.date.month, b.value.date.day));
      if (byDay != 0) return byDay;
      return a.key.compareTo(b.key);
    });
  for (final entry in orderedSells) {
    final trade = entry.value;
    final key = _tradeKey(trade.date, trade.amountBtc, trade.pricePerBtc, trade.currency, true);
    if (!seen.add(key)) {
      leftOut++;
      continue;
    }
    final candidate = Sale(
      id: 'ex-s-${trade.date.millisecondsSinceEpoch}-${seq++}',
      date: trade.date,
      amountBTC: trade.amountBtc,
      price: trade.pricePerBtc,
      originalCurrency: trade.currency,
    );
    if (!holdingsStayNonNegative(nextPurchases, [...nextSales, candidate])) {
      seen.remove(key);
      leftOut++;
      continue;
    }
    nextSales.add(candidate);
    salesAdded++;
  }

  return ExchangeMergeResult(
    purchases: nextPurchases,
    sales: nextSales,
    purchasesAdded: purchasesAdded,
    salesAdded: salesAdded,
    rowsLeftOut: leftOut,
  );
}

String _tradeKey(DateTime date, double amount, double price, Currency currency, bool isSale) {
  final day = '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
  return '${isSale ? 's' : 'p'}|$day|${amount.toStringAsFixed(8)}|${price.toStringAsFixed(8)}|${currency.name}';
}

const Map<String, Currency> _quoteCurrencies = {
  'USD': Currency.USD,
  'USDT': Currency.USD,
  'USDC': Currency.USD,
  'DAI': Currency.USD,
  'BUSD': Currency.USD,
  'TUSD': Currency.USD,
  'USDP': Currency.USD,
  'GUSD': Currency.USD,
  'FDUSD': Currency.USD,
  'PYUSD': Currency.USD,
  'USDD': Currency.USD,
  'USD1': Currency.USD,
  'RLUSD': Currency.USD,
  'EUR': Currency.EUR,
  'EURC': Currency.EUR,
  'EURT': Currency.EUR,
  'EUROC': Currency.EUR,
  'AEUR': Currency.EUR,
  'EURS': Currency.EUR,
  'GBP': Currency.GBP,
  'CAD': Currency.CAD,
  'AUD': Currency.AUD,
  'JPY': Currency.JPY,
  'CNY': Currency.CNY,
  'ZUSD': Currency.USD,
  'ZEUR': Currency.EUR,
  'ZGBP': Currency.GBP,
  'ZCAD': Currency.CAD,
  'ZAUD': Currency.AUD,
  'ZJPY': Currency.JPY,
  'ZCNY': Currency.CNY,
};

final List<String> _quoteCodes = _quoteCurrencies.keys.toList()
  ..sort((a, b) => b.length.compareTo(a.length));

bool _isBitcoin(String code) {
  final c = code.toUpperCase();
  return c == 'BTC' || c == 'XBT' || c == 'XXBT';
}

Currency? _quoteCurrency(String code) => _quoteCurrencies[code.toUpperCase()];

class _Pair {
  final String base;
  final String quote;
  const _Pair(this.base, this.quote);
}

_Pair? _splitPair(String raw) {
  final pair = raw.toUpperCase().replaceAll(RegExp(r'[\s\-/]'), '');
  if (pair.isEmpty) return null;
  for (final quote in _quoteCodes) {
    if (pair.endsWith(quote) && pair.length > quote.length) {
      return _Pair(pair.substring(0, pair.length - quote.length), quote);
    }
  }
  return null;
}

ExchangeParse _parseCoinbase(List<String> headers, List<List<String>> rows) {
  final typeCol = _column(headers, ['transaction type']);
  final assetCol = _column(headers, ['asset']);
  final qtyCol = _column(headers, ['quantity transacted']);
  final currencyCol = _column(headers, ['spot price currency', 'price currency']);
  final spotCol = _column(headers, ['spot price at transaction', 'price at transaction']);
  final totalCol = _columnWhere(headers, (h) => h.startsWith('total'));
  final feeCol = _column(headers, ['fees and/or spread', 'fees']);
  final notesCol = _column(headers, ['notes']);
  final timeCol = _column(headers, ['timestamp', 'date']);
  final trades = <ExchangeTrade>[];
  var leftOut = 0;
  for (final row in rows) {
    if (_rowEmpty(row)) continue;
    final type = _cell(row, typeCol).toLowerCase();
    final notes = _cell(row, notesCol);
    final fromNote = type.contains('convert') ? _tradeFromConvertNote(notes, _cell(row, timeCol)) : null;
    if (fromNote != null) {
      trades.add(fromNote);
      continue;
    }
    final buy = type == 'buy' || type == 'advanced trade buy';
    final sell = type == 'sell' || type == 'advanced trade sell';
    if (!buy && !sell) {
      leftOut++;
      continue;
    }
    if (!_isBitcoin(_cell(row, assetCol))) {
      leftOut++;
      continue;
    }
    final currency = _quoteCurrency(_cell(row, currencyCol));
    final qty = _number(_cell(row, qtyCol))?.abs();
    final date = _calendarDay(_cell(row, timeCol));
    if (currency == null || qty == null || qty <= 0 || date == null) {
      leftOut++;
      continue;
    }
    final total = _number(_cell(row, totalCol))?.abs();
    final spot = _number(_cell(row, spotCol));
    final fee = _number(_cell(row, feeCol))?.abs();
    double? price;
    if (total != null && total > 0) {
      price = total / qty;
    } else if (spot != null && spot > 0) {
      final feeEach = (fee != null && fee > 0) ? fee / qty : 0.0;
      price = sell ? spot - feeEach : spot + feeEach;
    }
    final trade = _trade(date, qty, price, currency, sell);
    if (trade == null) {
      leftOut++;
    } else {
      trades.add(trade);
    }
  }
  return ExchangeParse(trades: trades, rowsLeftOut: leftOut);
}

ExchangeTrade? _tradeFromConvertNote(String notes, String when) {
  final match = RegExp(
    r'converted\s+([0-9][0-9.,]*)\s+([A-Za-z0-9]+)\s+to\s+([0-9][0-9.,]*)\s+([A-Za-z0-9]+)',
    caseSensitive: false,
  ).firstMatch(notes);
  if (match == null) return null;
  final fromQty = _number(match.group(1)!);
  final fromCode = match.group(2)!;
  final toQty = _number(match.group(3)!);
  final toCode = match.group(4)!;
  final date = _calendarDay(when);
  if (fromQty == null || toQty == null || fromQty <= 0 || toQty <= 0 || date == null) return null;
  if (_isBitcoin(fromCode)) {
    final currency = _quoteCurrency(toCode);
    if (currency == null) return null;
    return _trade(date, fromQty, toQty / fromQty, currency, true);
  }
  if (_isBitcoin(toCode)) {
    final currency = _quoteCurrency(fromCode);
    if (currency == null) return null;
    return _trade(date, toQty, fromQty / toQty, currency, false);
  }
  return null;
}

ExchangeParse _parseKraken(List<String> headers, List<List<String>> rows) {
  final pairCol = _column(headers, ['pair']);
  final timeCol = _column(headers, ['time']);
  final typeCol = _column(headers, ['type']);
  final costCol = _column(headers, ['cost']);
  final feeCol = _column(headers, ['fee']);
  final volCol = _column(headers, ['vol']);
  final priceCol = _column(headers, ['price']);
  final trades = <ExchangeTrade>[];
  var leftOut = 0;
  for (final row in rows) {
    if (_rowEmpty(row)) continue;
    final side = _cell(row, typeCol).toLowerCase();
    final buy = side == 'buy';
    final sell = side == 'sell';
    final pair = _splitPair(_cell(row, pairCol));
    if ((!buy && !sell) || pair == null || !_isBitcoin(pair.base)) {
      leftOut++;
      continue;
    }
    final currency = _quoteCurrency(pair.quote);
    final vol = _number(_cell(row, volCol));
    final date = _calendarDay(_cell(row, timeCol));
    if (currency == null || vol == null || vol <= 0 || date == null) {
      leftOut++;
      continue;
    }
    // Kraken's fee column is the quote-currency commission and is not inside cost.
    final cost = _number(_cell(row, costCol));
    final fee = _number(_cell(row, feeCol))?.abs() ?? 0;
    final quoted = cost ?? ((_number(_cell(row, priceCol)) ?? 0) * vol);
    final net = buy ? quoted + fee : quoted - fee;
    final trade = _trade(date, vol, vol == 0 ? null : net / vol, currency, sell);
    if (trade == null) {
      leftOut++;
    } else {
      trades.add(trade);
    }
  }
  return ExchangeParse(trades: trades, rowsLeftOut: leftOut);
}

ExchangeParse _parseBinance(List<String> headers, List<List<String>> rows) {
  final dateCol = _column(headers, ['date(utc)', 'date', 'time']);
  final pairCol = _column(headers, ['pair']);
  final sideCol = _column(headers, ['side', 'type']);
  final priceCol = _column(headers, ['price']);
  final executedCol = _column(headers, ['executed', 'quantity']);
  final amountCol = _column(headers, ['amount']);
  final feeCol = _column(headers, ['fee']);
  final feeCoinCol = _column(headers, ['fee coin', 'fee currency']);
  final trades = <ExchangeTrade>[];
  var leftOut = 0;
  for (final row in rows) {
    if (_rowEmpty(row)) continue;
    final side = _cell(row, sideCol).toLowerCase();
    final buy = side == 'buy';
    final sell = side == 'sell';
    final pair = _splitPair(_cell(row, pairCol));
    if ((!buy && !sell) || pair == null || !_isBitcoin(pair.base)) {
      leftOut++;
      continue;
    }
    final currency = _quoteCurrency(pair.quote);
    final executed = _sized(_cell(row, executedCol));
    final amount = _sized(_cell(row, amountCol));
    final date = _calendarDay(_cell(row, dateCol));
    if (currency == null || executed == null || executed.amount <= 0 || date == null) {
      leftOut++;
      continue;
    }
    final quoteAmount = amount?.amount ?? ((_number(_cell(row, priceCol)) ?? 0) * executed.amount);
    final fee = _sized(_cell(row, feeCol));
    final feeCoin = (fee?.asset ?? '').isNotEmpty
        ? fee!.asset
        : _cell(row, feeCoinCol).toUpperCase();
    final feeAmount = fee?.amount ?? 0;
    double btc = executed.amount;
    double quote = quoteAmount;
    if (feeAmount > 0 && _isBitcoin(feeCoin)) {
      btc = buy ? executed.amount - feeAmount : executed.amount + feeAmount;
    } else if (feeAmount > 0 && (feeCoin.isEmpty || _quoteCurrency(feeCoin) == currency)) {
      quote = buy ? quoteAmount + feeAmount : quoteAmount - feeAmount;
    }
    final trade = _trade(date, btc, btc == 0 ? null : quote / btc, currency, sell);
    if (trade == null) {
      leftOut++;
    } else {
      trades.add(trade);
    }
  }
  return ExchangeParse(trades: trades, rowsLeftOut: leftOut);
}

ExchangeTrade? _trade(DateTime date, double amount, double? price, Currency currency, bool isSale) {
  if (price == null || price <= 0 || amount <= 0) return null;
  final roundedAmount = double.parse(amount.toStringAsFixed(8));
  final roundedPrice = double.parse(price.toStringAsFixed(8));
  if (roundedAmount <= 0 || roundedPrice <= 0) return null;
  return ExchangeTrade(
    date: DateTime(date.year, date.month, date.day),
    amountBtc: roundedAmount,
    pricePerBtc: roundedPrice,
    currency: currency,
    isSale: isSale,
  );
}

bool _isCoinbaseHeader(List<String> headers) =>
    headers.contains('transaction type') && headers.contains('quantity transacted');

bool _isKrakenHeader(List<String> headers) =>
    headers.contains('pair') &&
    headers.contains('vol') &&
    (headers.contains('ordertxid') || headers.contains('cost'));

bool _isBinanceHeader(List<String> headers) =>
    headers.contains('pair') &&
    (headers.contains('side') || headers.contains('type')) &&
    (headers.contains('executed') || headers.contains('date(utc)')) &&
    !headers.contains('vol');

List<List<String>> _decodeRows(String csvString) {
  var text = csvString;
  if (text.startsWith('\uFEFF')) text = text.substring(1);
  text = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final delimiter = _delimiter(text);
  final raw = CsvToListConverter(
    fieldDelimiter: delimiter,
    shouldParseNumbers: false,
    allowInvalid: true,
    eol: '\n',
  ).convert(text);
  return raw.map((row) => row.map((cell) => cell.toString().trim()).toList()).toList();
}

String _delimiter(String csvString) {
  final lines = csvString.split('\n').take(5);
  var commas = 0, semis = 0, tabs = 0;
  for (final line in lines) {
    commas += ','.allMatches(line).length;
    semis += ';'.allMatches(line).length;
    tabs += '\t'.allMatches(line).length;
  }
  if (tabs > commas && tabs > semis) return '\t';
  if (semis > commas && semis > tabs) return ';';
  return ',';
}

String _norm(String value) => value.toLowerCase().replaceAll('\uFEFF', '').trim();

int _column(List<String> headers, List<String> names) {
  for (final name in names) {
    final index = headers.indexOf(name);
    if (index >= 0) return index;
  }
  return -1;
}

int _columnWhere(List<String> headers, bool Function(String header) test) {
  for (var i = 0; i < headers.length; i++) {
    if (test(headers[i])) return i;
  }
  return -1;
}

String _cell(List<String> row, int index) {
  if (index < 0 || index >= row.length) return '';
  return row[index].trim();
}

bool _rowEmpty(List<String> row) => row.every((cell) => cell.trim().isEmpty);

double? _number(String raw) {
  var text = raw.trim().replaceAll(' ', '');
  if (text.isEmpty) return null;
  text = text.replaceAll(RegExp(r'[^0-9,.\-]'), '');
  if (text.isEmpty || text == '-' || text == '.' || text == ',') return null;
  if (text.contains(',') && text.contains('.')) {
    if (text.lastIndexOf(',') > text.lastIndexOf('.')) {
      text = text.replaceAll('.', '').replaceAll(',', '.');
    } else {
      text = text.replaceAll(',', '');
    }
  } else if (text.contains(',')) {
    final parts = text.split(',');
    if (parts.length == 2 && parts[1].length <= 2) {
      text = '${parts[0]}.${parts[1]}';
    } else {
      text = text.replaceAll(',', '');
    }
  }
  return double.tryParse(text);
}

class _Sized {
  final double amount;
  final String asset;
  const _Sized(this.amount, this.asset);
}

_Sized? _sized(String raw) {
  final match = RegExp(r'^([+-]?[0-9][0-9.,]*)\s*([A-Za-z][A-Za-z0-9]*)?$').firstMatch(raw.trim());
  if (match == null) return null;
  final amount = _number(match.group(1)!);
  if (amount == null) return null;
  return _Sized(amount.abs(), (match.group(2) ?? '').toUpperCase());
}

/// Calendar day from an exchange timestamp. A time with no zone is UTC, which
/// is how these files label the column, and the day is stored without a zone
/// so the date on screen matches the statement.
DateTime? _calendarDay(String raw) {
  var text = raw.trim();
  if (text.isEmpty) return null;
  text = text.replaceFirst(RegExp(r'\s+UTC$', caseSensitive: false), '');
  if (RegExp(r'^\d{4}-\d{2}-\d{2} ').hasMatch(text)) {
    text = text.replaceFirst(' ', 'T');
  }
  text = text.replaceFirstMapped(RegExp(r'\.(\d+)'), (match) {
    var fraction = match.group(1)!;
    if (fraction.length > 6) fraction = fraction.substring(0, 6);
    return '.$fraction';
  });
  final hasZone = text.endsWith('Z') || RegExp(r'[+-]\d{2}:?\d{2}$').hasMatch(text);
  if (!hasZone && text.contains('T')) text = '${text}Z';
  final parsed = DateTime.tryParse(text);
  if (parsed == null) return null;
  final utc = parsed.toUtc();
  return DateTime(utc.year, utc.month, utc.day);
}
