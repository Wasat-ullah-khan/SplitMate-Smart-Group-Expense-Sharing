import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/exchange_rate.dart';
import '../models/expense.dart';

/// Exception thrown by [ExchangeRateService] containing a readable message.
class ExchangeRateException implements Exception {
  const ExchangeRateException(
    this.message, {
    this.statusCode,
    this.code,
  });

  final String message;
  final int? statusCode;
  final String? code;

  @override
  String toString() => message;
}

/// Client for the Frankfurter v2 reference exchange-rate API
/// (`https://api.frankfurter.dev`).
///
/// Includes simple in-memory caching (1 hour default), in-flight request
/// deduplication, strict JSON/rate validation, and user-friendly error mapping.
/// Never stores exchange rates in Firestore or mutates financial records.
class ExchangeRateService {
  ExchangeRateService({
    http.Client? httpClient,
    this.cacheDuration = defaultCacheDuration,
    this.timeout = defaultTimeout,
    DateTime Function()? clock,
  })  : _httpClient = httpClient ?? http.Client(),
        _ownsHttpClient = httpClient == null,
        _clock = clock ?? DateTime.now;

  static const String baseUrl = 'https://api.frankfurter.dev';
  static const String apiSourceName = 'Frankfurter';
  static const Duration defaultCacheDuration = Duration(hours: 1);
  static const Duration defaultTimeout = Duration(seconds: 10);

  final http.Client _httpClient;
  final bool _ownsHttpClient;
  final Duration cacheDuration;
  final Duration timeout;
  final DateTime Function() _clock;

  /// Closes the internal [http.Client] if this service created it.
  void dispose() {
    if (_ownsHttpClient) {
      _httpClient.close();
    }
  }

  List<SupportedCurrency>? _supportedCurrenciesCache;
  DateTime? _currenciesFetchedAt;
  Future<List<SupportedCurrency>>? _inFlightCurrencies;

  final Map<String, ExchangeRate> _rateCache = {};
  final Map<String, Future<ExchangeRate>> _inFlightRates = {};

  /// Clears in-memory currency and rate caches.
  void clearCache() {
    _supportedCurrenciesCache = null;
    _currenciesFetchedAt = null;
    _rateCache.clear();
  }

  /// Fetches supported currencies from `GET /v2/currencies`.
  Future<List<SupportedCurrency>> getSupportedCurrencies({
    bool forceRefresh = false,
  }) async {
    final now = _clock();
    final cached = _supportedCurrenciesCache;
    final fetchedAt = _currenciesFetchedAt;
    if (!forceRefresh &&
        cached != null &&
        fetchedAt != null &&
        now.difference(fetchedAt) < cacheDuration) {
      return cached;
    }

    final existing = _inFlightCurrencies;
    if (existing != null && !forceRefresh) {
      return existing;
    }

    final future = _fetchSupportedCurrencies();
    _inFlightCurrencies = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightCurrencies, future)) {
        _inFlightCurrencies = null;
      }
    }
  }

  Future<List<SupportedCurrency>> _fetchSupportedCurrencies() async {
    final uri = Uri.parse('$baseUrl/v2/currencies');
    final body = await _getJsonString(uri);
    final dynamic decoded = _decodeJson(body);

    final result = <SupportedCurrency>[];
    if (decoded is List) {
      for (final item in decoded) {
        if (item is Map) {
          final code = ((item['iso_code'] ?? item['code']) as String? ?? '')
              .trim()
              .toUpperCase();
          final name = (item['name'] as String? ?? '').trim();
          final symbol = (item['symbol'] as String?)?.trim();
          if (code.isNotEmpty) {
            result.add(
              SupportedCurrency(
                code: code,
                name: name.isNotEmpty ? name : code,
                symbol: symbol != null && symbol.isNotEmpty ? symbol : null,
              ),
            );
          }
        }
      }
    } else if (decoded is Map) {
      for (final entry in decoded.entries) {
        final code = entry.key.toString().trim().toUpperCase();
        final name = entry.value.toString().trim();
        if (code.isNotEmpty) {
          result.add(
            SupportedCurrency(
              code: code,
              name: name.isNotEmpty ? name : code,
            ),
          );
        }
      }
    } else {
      throw const ExchangeRateException(
        'Unable to read supported currencies.',
        code: 'invalid-response',
      );
    }

    if (result.isEmpty) {
      throw const ExchangeRateException(
        'Unable to read supported currencies.',
        code: 'empty-response',
      );
    }

    result.sort((a, b) => a.code.compareTo(b.code));
    final immutable = List<SupportedCurrency>.unmodifiable(result);
    _supportedCurrenciesCache = immutable;
    _currenciesFetchedAt = _clock();
    return immutable;
  }

  /// Fetches the exchange rate for [base] -> [quote] via
  /// `GET /v2/rate/{base}/{quote}`.
  Future<ExchangeRate> getExchangeRate({
    required String base,
    required String quote,
    bool forceRefresh = false,
  }) async {
    final normalizedBase = base.trim().toUpperCase();
    final normalizedQuote = quote.trim().toUpperCase();
    if (normalizedBase.isEmpty || normalizedQuote.isEmpty) {
      throw const ExchangeRateException(
        'Please select valid source and target currencies.',
        code: 'invalid-argument',
      );
    }

    if (normalizedBase == normalizedQuote) {
      final now = _clock();
      return ExchangeRate(
        base: normalizedBase,
        quote: normalizedQuote,
        rate: 1.0,
        date: _formatIsoDate(now),
        fetchedAt: now,
        isFromCache: false,
      );
    }

    final key = '$normalizedBase->$normalizedQuote';
    final now = _clock();
    final cached = _rateCache[key];
    if (!forceRefresh &&
        cached != null &&
        now.difference(cached.fetchedAt) < cacheDuration) {
      return cached.copyWith(isFromCache: true);
    }

    final inFlight = _inFlightRates[key];
    if (inFlight != null && !forceRefresh) {
      return inFlight;
    }

    final future = _fetchExchangeRate(
      base: normalizedBase,
      quote: normalizedQuote,
      cacheKey: key,
    );
    _inFlightRates[key] = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightRates[key], future)) {
        _inFlightRates.remove(key);
      }
    }
  }

  Future<ExchangeRate> _fetchExchangeRate({
    required String base,
    required String quote,
    required String cacheKey,
  }) async {
    final uri = Uri.parse(
      '$baseUrl/v2/rate/${base.toLowerCase()}/${quote.toLowerCase()}',
    );
    final body = await _getJsonString(uri);
    final dynamic decoded = _decodeJson(body);

    if (decoded is! Map) {
      throw const ExchangeRateException(
        'Unable to retrieve the latest exchange rate.',
        code: 'invalid-response',
      );
    }

    final rawRate = decoded['rate'];
    if (rawRate is! num || !rawRate.isFinite || rawRate <= 0) {
      throw const ExchangeRateException(
        'Unable to retrieve a valid exchange rate.',
        code: 'invalid-rate',
      );
    }

    final rawDate = (decoded['date'] as String? ?? '').trim();
    if (rawDate.isEmpty) {
      throw const ExchangeRateException(
        'Unable to retrieve exchange rate date.',
        code: 'missing-date',
      );
    }

    final parsedBase =
        (decoded['base'] as String? ?? base).trim().toUpperCase();
    final parsedQuote =
        (decoded['quote'] as String? ?? quote).trim().toUpperCase();

    final rate = ExchangeRate(
      base: parsedBase.isEmpty ? base : parsedBase,
      quote: parsedQuote.isEmpty ? quote : parsedQuote,
      rate: rawRate.toDouble(),
      date: rawDate,
      fetchedAt: _clock(),
      isFromCache: false,
    );
    _rateCache[cacheKey] = rate;
    return rate;
  }

  /// Converts [amount] from [fromCurrency] to [toCurrency] for informational
  /// display only. Never modifies Firestore financial records.
  Future<CurrencyConversionResult> convert({
    required double amount,
    required String fromCurrency,
    required String toCurrency,
    bool forceRefresh = false,
  }) async {
    if (!amount.isFinite || amount <= 0) {
      throw const ExchangeRateException(
        'Please enter an amount greater than zero.',
        code: 'invalid-argument',
      );
    }

    final from = fromCurrency.trim().toUpperCase();
    final to = toCurrency.trim().toUpperCase();
    if (from.isEmpty || to.isEmpty) {
      throw const ExchangeRateException(
        'Please select both source and target currencies.',
        code: 'invalid-argument',
      );
    }

    if (from == to) {
      return CurrencyConversionResult(
        originalAmount: amount,
        fromCurrency: from,
        convertedAmount: roundAmount(amount),
        toCurrency: to,
        rate: 1.0,
        rateDate: _formatIsoDate(_clock()),
        source: apiSourceName,
        isFromCache: false,
      );
    }

    final cachedSupported = _supportedCurrenciesCache;
    if (cachedSupported != null &&
        (!cachedSupported.any((c) => c.code == from) ||
            !cachedSupported.any((c) => c.code == to))) {
      throw const ExchangeRateException(
        'This currency pair is not supported.',
        code: 'unsupported-currency',
      );
    }

    final key = '$from->$to';
    final previouslyCached = _rateCache[key];

    try {
      final exchangeRate = await getExchangeRate(
        base: from,
        quote: to,
        forceRefresh: forceRefresh,
      );
      return CurrencyConversionResult(
        originalAmount: amount,
        fromCurrency: from,
        convertedAmount: roundAmount(amount * exchangeRate.rate),
        toCurrency: to,
        rate: exchangeRate.rate,
        rateDate: exchangeRate.date,
        source: apiSourceName,
        isFromCache: exchangeRate.isFromCache,
      );
    } on ExchangeRateException {
      if (forceRefresh && previouslyCached != null) {
        return CurrencyConversionResult(
          originalAmount: amount,
          fromCurrency: from,
          convertedAmount: roundAmount(amount * previouslyCached.rate),
          toCurrency: to,
          rate: previouslyCached.rate,
          rateDate: previouslyCached.date,
          source: apiSourceName,
          isFromCache: true,
          warningMessage:
              'The exchange rate could not be refreshed. Showing the previously cached rate.',
        );
      }
      rethrow;
    }
  }

  Future<String> _getJsonString(Uri uri) async {
    http.Response response;
    try {
      response = await _httpClient.get(uri).timeout(timeout);
    } on TimeoutException {
      throw const ExchangeRateException(
        'The request timed out. Please try again.',
        code: 'timeout',
      );
    } on SocketException {
      throw const ExchangeRateException(
        'Please check your internet connection.',
        code: 'network-error',
      );
    } on http.ClientException {
      throw const ExchangeRateException(
        'Please check your internet connection.',
        code: 'network-error',
      );
    } catch (_) {
      throw const ExchangeRateException(
        'Unable to retrieve the latest exchange rate.',
        code: 'unknown-error',
      );
    }

    if (response.statusCode == 200) {
      return response.body;
    }
    if (response.statusCode == 400) {
      throw ExchangeRateException(
        'Invalid currency conversion request.',
        statusCode: response.statusCode,
        code: 'bad-request',
      );
    }
    if (response.statusCode == 404 || response.statusCode == 422) {
      throw ExchangeRateException(
        'This currency pair is not supported.',
        statusCode: response.statusCode,
        code: 'unsupported-currency',
      );
    }
    if (response.statusCode >= 500) {
      throw ExchangeRateException(
        'The exchange rate service is temporarily unavailable. Please try again.',
        statusCode: response.statusCode,
        code: 'server-error',
      );
    }
    throw ExchangeRateException(
      'Unable to retrieve the latest exchange rate.',
      statusCode: response.statusCode,
      code: 'http-error',
    );
  }

  dynamic _decodeJson(String body) {
    try {
      return jsonDecode(body);
    } on FormatException {
      throw const ExchangeRateException(
        'Unable to retrieve the latest exchange rate.',
        code: 'invalid-json',
      );
    }
  }

  static String _formatIsoDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }
}
