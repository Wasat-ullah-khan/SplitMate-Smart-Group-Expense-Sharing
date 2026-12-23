import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:splitmate/services/exchange_rate_service.dart';

void main() {
  group('ExchangeRateService', () {
    test('1-3. fetches rate, parses JSON, and calculates conversion accurately', () async {
      final client = MockClient((request) async {
        expect(request.url.toString(), 'https://api.frankfurter.dev/v2/rate/usd/pkr');
        return http.Response(
          jsonEncode({
            'date': '2026-12-23',
            'base': 'USD',
            'quote': 'PKR',
            'rate': 276.93,
          }),
          200,
        );
      });

      final service = ExchangeRateService(httpClient: client);
      final result = await service.convert(
        amount: 100,
        fromCurrency: 'usd',
        toCurrency: 'pkr',
      );

      expect(result.originalAmount, 100);
      expect(result.fromCurrency, 'USD');
      expect(result.toCurrency, 'PKR');
      expect(result.rate, 276.93);
      expect(result.convertedAmount, 27693.0);
      expect(result.rateDate, '2026-12-23');
      expect(result.source, 'Frankfurter');
      expect(result.isFromCache, isFalse);
    });

    test('4. same-currency conversion returns rate 1 without HTTP request', () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      });

      final service = ExchangeRateService(httpClient: client);
      final result = await service.convert(
        amount: 250.5,
        fromCurrency: 'PKR',
        toCurrency: 'pkr',
      );

      expect(calls, 0);
      expect(result.rate, 1.0);
      expect(result.convertedAmount, 250.5);
    });

    test('5-6. verifies supported currencies and rejects unsupported pair', () async {
      final client = MockClient((request) async {
        if (request.url.path == '/v2/currencies') {
          return http.Response(
            jsonEncode([
              {'iso_code': 'USD', 'name': 'US Dollar', 'symbol': r'$'},
              {'iso_code': 'EUR', 'name': 'Euro', 'symbol': '€'},
            ]),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{}', 404);
      });

      final service = ExchangeRateService(httpClient: client);
      final currencies = await service.getSupportedCurrencies();
      expect(currencies.map((c) => c.code).toList(), ['EUR', 'USD']);

      await expectLater(
        () => service.convert(
          amount: 50,
          fromCurrency: 'USD',
          toCurrency: 'XYZ',
        ),
        throwsA(
          isA<ExchangeRateException>().having(
            (e) => e.message,
            'message',
            'This currency pair is not supported.',
          ),
        ),
      );
    });

    test('7-10. maps HTTP 400, 404, 422, and 500 to user-friendly messages', () async {
      final cases = {
        400: 'Invalid currency conversion request.',
        404: 'This currency pair is not supported.',
        422: 'This currency pair is not supported.',
        500: 'The exchange rate service is temporarily unavailable. Please try again.',
      };

      for (final entry in cases.entries) {
        final client = MockClient(
          (_) async => http.Response('error', entry.key),
        );
        final service = ExchangeRateService(httpClient: client);
        await expectLater(
          () => service.getExchangeRate(base: 'USD', quote: 'EUR'),
          throwsA(
            isA<ExchangeRateException>().having(
              (e) => e.message,
              'message',
              entry.value,
            ),
          ),
        );
      }
    });

    test('11. handles network failure cleanly', () async {
      final client = MockClient((_) async {
        throw const SocketException('No internet');
      });
      final service = ExchangeRateService(httpClient: client);

      await expectLater(
        () => service.getExchangeRate(base: 'USD', quote: 'EUR'),
        throwsA(
          isA<ExchangeRateException>().having(
            (e) => e.message,
            'message',
            'Please check your internet connection.',
          ),
        ),
      );
    });

    test('12. handles timeout cleanly', () async {
      final client = MockClient((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        return http.Response('{}', 200);
      });
      final service = ExchangeRateService(
        httpClient: client,
        timeout: const Duration(milliseconds: 20),
      );

      await expectLater(
        () => service.getExchangeRate(base: 'USD', quote: 'EUR'),
        throwsA(
          isA<ExchangeRateException>().having(
            (e) => e.message,
            'message',
            'The request timed out. Please try again.',
          ),
        ),
      );
    });

    test('13-15. rejects invalid JSON, missing rate field, and non-positive rate', () async {
      final invalidBodies = [
        'not json',
        jsonEncode({'date': '2026-12-23', 'base': 'USD', 'quote': 'EUR'}),
        jsonEncode({'date': '2026-12-23', 'base': 'USD', 'quote': 'EUR', 'rate': -1.5}),
        jsonEncode({'date': '2026-12-23', 'base': 'USD', 'quote': 'EUR', 'rate': 0}),
      ];

      for (final body in invalidBodies) {
        final client = MockClient((_) async => http.Response(body, 200));
        final service = ExchangeRateService(httpClient: client);
        await expectLater(
          () => service.getExchangeRate(base: 'USD', quote: 'EUR'),
          throwsA(isA<ExchangeRateException>()),
        );
      }
    });

    test('16-18. caches rate within duration, refetches after expiry, and falls back to cached rate on failed manual refresh', () async {
      var now = DateTime(2026, 12, 23, 12, 0);
      var callCount = 0;
      var shouldFail = false;

      final client = MockClient((_) async {
        callCount++;
        if (shouldFail) {
          return http.Response('fail', 500);
        }
        return http.Response(
          jsonEncode({
            'date': '2026-12-23',
            'base': 'USD',
            'quote': 'EUR',
            'rate': callCount == 1 ? 0.90 : 0.95,
          }),
          200,
        );
      });

      final service = ExchangeRateService(
        httpClient: client,
        cacheDuration: const Duration(hours: 1),
        clock: () => now,
      );

      // Initial fetch
      final r1 = await service.convert(amount: 100, fromCurrency: 'USD', toCurrency: 'EUR');
      expect(callCount, 1);
      expect(r1.convertedAmount, 90.0);
      expect(r1.isFromCache, isFalse);

      // Cache hit within 1 hour
      now = now.add(const Duration(minutes: 30));
      final r2 = await service.convert(amount: 100, fromCurrency: 'USD', toCurrency: 'EUR');
      expect(callCount, 1);
      expect(r2.convertedAmount, 90.0);
      expect(r2.isFromCache, isTrue);

      // Failed manual refresh returns previously cached rate with warning
      shouldFail = true;
      final rFallback = await service.convert(
        amount: 100,
        fromCurrency: 'USD',
        toCurrency: 'EUR',
        forceRefresh: true,
      );
      expect(callCount, 2);
      expect(rFallback.isFromCache, isTrue);
      expect(rFallback.convertedAmount, 90.0);
      expect(
        rFallback.warningMessage,
        'The exchange rate could not be refreshed. Showing the previously cached rate.',
      );

      // Cache expired -> fetches fresh rate
      shouldFail = false;
      now = now.add(const Duration(hours: 2));
      final r3 = await service.convert(amount: 100, fromCurrency: 'USD', toCurrency: 'EUR');
      expect(callCount, 3);
      expect(r3.convertedAmount, 95.0);
      expect(r3.isFromCache, isFalse);
    });
  });
}
