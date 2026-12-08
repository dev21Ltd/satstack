import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:satstack/constants.dart';
import 'package:satstack/exchange_import.dart';
import 'package:satstack/models.dart';

void main() {
  test('Coinbase buy and sell include the fee and skip the other rows', () {
    final parsed = parseExchangeCsv('''
Timestamp,Transaction Type,Asset,Quantity Transacted,Spot Price Currency,Spot Price at Transaction,Subtotal,Total (inclusive of fees and/or spread),Fees and/or Spread,Notes
2026-02-02T15:00:00Z,Buy,BTC,0.01,USD,50000,500,505,5,bought
2026-02-03T15:00:00Z,Sell,BTC,0.005,USD,60000,300,297,3,sold
2026-02-04T15:00:00Z,Send,BTC,0.1,USD,,,,,
2026-02-05T15:00:00Z,Buy,ETH,1,USD,3000,3000,3010,10,
2026-02-06T15:00:00Z,Rewards Income,BTC,0.0001,USD,50000,,,,
2026-02-10T12:00:00Z,Convert,BTC,0.02,USD,50000,1000,1000,0,Converted 0.02 BTC to 1000.00 USDC
2026-02-11T12:00:00Z,Advanced Trade Buy,BTC,0.003,GBP,40000,120,121.2,1.2,
2026-02-12T12:00:00Z,Buy,BTC,0.004,USDT,51000,204,204.5,0.5,
''');
    expect(parsed, isNotNull);
    expect(parsed!.rowsLeftOut, 3);
    expect(parsed.trades, hasLength(5));

    final buy = parsed.trades[0];
    expect(buy.isSale, isFalse);
    expect(buy.date, DateTime(2026, 2, 2));
    expect(buy.amountBtc, 0.01);
    expect(buy.pricePerBtc, 50500);
    expect(buy.currency, Currency.USD);

    final sell = parsed.trades[1];
    expect(sell.isSale, isTrue);
    expect(sell.amountBtc, 0.005);
    expect(sell.pricePerBtc, 59400);
    expect(sell.currency, Currency.USD);

    final convert = parsed.trades[2];
    expect(convert.isSale, isTrue);
    expect(convert.amountBtc, 0.02);
    expect(convert.pricePerBtc, 50000);
    expect(convert.currency, Currency.USD);

    final gbp = parsed.trades[3];
    expect(gbp.currency, Currency.GBP);
    expect(gbp.pricePerBtc, closeTo(40400, 0.001));

    expect(parsed.trades[4].currency, Currency.USD);
    expect(parsed.trades[4].pricePerBtc, closeTo(51125, 0.001));
  });

  test('Binance spot file maps USDT to USD and applies the fee', () {
    final parsed = parseExchangeCsv('''
Date(UTC),Pair,Side,Price,Executed,Amount,Fee
2026-02-02 15:00:10,BTCUSDT,BUY,67000.00,0.01000000BTC,670.00000000USDT,0.00001000BTC
2026-02-02 16:00:10,ETHUSDT,BUY,3000,1.0ETH,3000USDT,0.001ETH
2026-02-08 10:00:00,BTCUSDT,SELL,68000.00,0.002BTC,136USDT,0.136USDT
2026-02-09 10:00:00,BTCUSDT,BUY,69000.00,0.001BTC,69USDT,0.0001BNB
''');
    expect(parsed, isNotNull);
    expect(parsed!.rowsLeftOut, 1);
    expect(parsed.trades, hasLength(3));

    final buy = parsed.trades[0];
    expect(buy.isSale, isFalse);
    expect(buy.currency, Currency.USD);
    expect(buy.date, DateTime(2026, 2, 2));
    expect(buy.amountBtc, double.parse((0.01 - 0.00001).toStringAsFixed(8)));
    expect(buy.pricePerBtc, double.parse((670 / 0.00999).toStringAsFixed(8)));

    final sell = parsed.trades[1];
    expect(sell.isSale, isTrue);
    expect(sell.amountBtc, 0.002);
    expect(sell.pricePerBtc, double.parse((135.864 / 0.002).toStringAsFixed(8)));

    final bnbFee = parsed.trades[2];
    expect(bnbFee.amountBtc, 0.001);
    expect(bnbFee.pricePerBtc, 69000);
  });

  test('Kraken trades use the quote fee and the Bitcoin pair codes', () {
    final parsed = parseExchangeCsv('''
txid,ordertxid,pair,time,type,ordertype,price,cost,fee,vol,margin,misc,ledgers
T1,O1,XXBTZUSD,2026-02-02 15:00:00.0000,buy,limit,50000.00,500.00,5.00,0.01,0,,
T2,O2,XETHZUSD,2026-02-02 16:00:00.0000,buy,limit,3000,3000,3,1,0,,
T3,O3,XXBTZEUR,2026-02-13 12:00:00.0000,sell,market,60000,300.00,3.00,0.005,0,,
T4,O4,XBTUSDT,2026-02-14 12:00:00.0000,buy,market,40000,40,0.4,0.001,0,,
''');
    expect(parsed, isNotNull);
    expect(parsed!.rowsLeftOut, 1);
    expect(parsed.trades, hasLength(3));
    expect(parsed.trades[0].currency, Currency.USD);
    expect(parsed.trades[0].amountBtc, 0.01);
    expect(parsed.trades[0].pricePerBtc, 50500);
    expect(parsed.trades[1].isSale, isTrue);
    expect(parsed.trades[1].currency, Currency.EUR);
    expect(parsed.trades[1].pricePerBtc, 59400);
    expect(parsed.trades[2].currency, Currency.USD);
    expect(parsed.trades[2].pricePerBtc, 40400);
  });

  test('SatStack CSV is not treated as an exchange file', () {
    const satstack = '''
SatStack Portfolio Export
Export Date,2026-01-01 00:00:00
Type,ID,Date,Amount BTC,Price per BTC,Currency,Total Value,Timestamp
PURCHASE,1,2020-01-01,0.5,10000,USD,5000,1
''';
    expect(parseExchangeCsv(satstack), isNull);
    expect(exchangeCsvRejection(satstack), isNull);
  });

  test('a Kraken ledgers file is refused', () {
    const ledgers = '''
txid,refid,time,type,subtype,aclass,asset,amount,fee,balance
L1,R1,2026-02-02 15:00:00,deposit,,currency,XXBT,0.1,0,0.1
''';
    expect(parseExchangeCsv(ledgers), isNull);
    expect(exchangeCsvRejection(ledgers), contains('not a trade export'));
  });

  test('the same trade is not added twice and a sale before the coins is left out', () {
    final parsed = parseExchangeCsv('''
Timestamp,Transaction Type,Asset,Quantity Transacted,Spot Price Currency,Spot Price at Transaction,Subtotal,Total (inclusive of fees and/or spread),Fees and/or Spread,Notes
2026-02-01T15:00:00Z,Sell,BTC,0.01,USD,60000,600,600,0,too early
2026-02-02T15:00:00Z,Buy,BTC,0.02,USD,50000,1000,1000,0,bought
2026-02-03T15:00:00Z,Sell,BTC,0.01,USD,60000,600,600,0,sold
2026-02-02T15:00:00Z,Buy,BTC,0.02,USD,50000,1000,1000,0,duplicate in the file
''')!;
    final once = mergeExchangeTrades(purchases: const [], sales: const [], parsed: parsed);
    expect(once.purchasesAdded, 1);
    expect(once.salesAdded, 1);
    expect(once.purchases.single.amountBTC, 0.02);
    expect(once.sales.single.date, DateTime(2026, 2, 3));
    expect(once.rowsLeftOut, 2);

    final twice = mergeExchangeTrades(purchases: once.purchases, sales: once.sales, parsed: parsed);
    expect(twice.purchasesAdded, 0);
    expect(twice.salesAdded, 0);
    expect(twice.purchases, hasLength(1));
    expect(twice.sales, hasLength(1));

    final kept = mergeExchangeTrades(
      purchases: [
        Purchase(id: 'hand', date: DateTime(2026, 2, 2), amountBTC: 0.02, pricePerBTC: 50000, cashCurrency: Currency.USD),
      ],
      sales: const [],
      parsed: parsed,
    );
    expect(kept.purchasesAdded, 0);
    expect(kept.salesAdded, 1);
    expect(kept.purchases, hasLength(1));
  });

  test('a ZIP uses the trade CSV inside it', () {
    const csv = '''
Date(UTC),Pair,Side,Price,Executed,Amount,Fee
2026-02-16 10:00:00,BTCEUR,BUY,40000,0.005,200,1
''';
    final archive = Archive()
      ..addFile(ArchiveFile('notes.txt', 4, utf8.encode('skip')))
      ..addFile(ArchiveFile('spot.csv', utf8.encode(csv).length, utf8.encode(csv)));
    final zip = ZipEncoder().encode(archive)!;
    final extracted = csvTextFromZip(zip);
    expect(extracted, isNotNull);
    final parsed = parseExchangeCsv(extracted!)!;
    expect(parsed.trades.single.currency, Currency.EUR);
    expect(parsed.trades.single.amountBtc, 0.005);
    expect(parsed.trades.single.pricePerBtc, closeTo(40200, 0.001));
  });

  test('the result sentence uses singular and plural', () {
    expect(
      const DataImportResult.exchange(purchasesAdded: 1, salesAdded: 0, rowsLeftOut: 1).message,
      'Added 1 purchase and 0 sales. 1 row left out.',
    );
    expect(
      const DataImportResult.exchange(purchasesAdded: 2, salesAdded: 2, rowsLeftOut: 0).message,
      'Added 2 purchases and 2 sales. 0 rows left out.',
    );
  });
}
