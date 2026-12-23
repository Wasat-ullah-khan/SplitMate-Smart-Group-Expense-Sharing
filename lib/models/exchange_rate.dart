/// Currency metadata returned by the Frankfurter `/v2/currencies` endpoint.
class SupportedCurrency {
  const SupportedCurrency({
    required this.code,
    required this.name,
    this.symbol,
  });

  final String code;
  final String name;
  final String? symbol;

  String get displayLabel => '$code — $name';
}

/// Exchange rate returned by the Frankfurter `/v2/rate/{base}/{quote}` endpoint.
class ExchangeRate {
  const ExchangeRate({
    required this.base,
    required this.quote,
    required this.rate,
    required this.date,
    required this.fetchedAt,
    this.isFromCache = false,
  });

  final String base;
  final String quote;
  final double rate;
  final String date;
  final DateTime fetchedAt;
  final bool isFromCache;

  ExchangeRate copyWith({
    String? base,
    String? quote,
    double? rate,
    String? date,
    DateTime? fetchedAt,
    bool? isFromCache,
  }) {
    return ExchangeRate(
      base: base ?? this.base,
      quote: quote ?? this.quote,
      rate: rate ?? this.rate,
      date: date ?? this.date,
      fetchedAt: fetchedAt ?? this.fetchedAt,
      isFromCache: isFromCache ?? this.isFromCache,
    );
  }
}

/// Result of converting an amount between two currencies for informational
/// display only. Never modifies Firestore financial records.
class CurrencyConversionResult {
  const CurrencyConversionResult({
    required this.originalAmount,
    required this.fromCurrency,
    required this.convertedAmount,
    required this.toCurrency,
    required this.rate,
    required this.rateDate,
    required this.source,
    required this.isFromCache,
    this.warningMessage,
  });

  final double originalAmount;
  final String fromCurrency;
  final double convertedAmount;
  final String toCurrency;
  final double rate;
  final String rateDate;
  final String source;
  final bool isFromCache;
  final String? warningMessage;
}
