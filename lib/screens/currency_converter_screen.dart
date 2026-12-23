import 'package:flutter/material.dart';

import '../models/exchange_rate.dart';
import '../models/group.dart';
import '../services/auth_service.dart';
import '../services/exchange_rate_service.dart';
import '../services/firestore_service.dart';
import '../theme/app_radii.dart';
import '../theme/app_semantic_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/app_navigation_drawer.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/custom_text_field.dart';
import '../widgets/loading_indicator.dart';

/// Informational currency converter powered by the Frankfurter v2 API.
/// Never modifies original SplitMate expenses, balances, or settlements.
class CurrencyConverterScreen extends StatefulWidget {
  const CurrencyConverterScreen({
    super.key,
    required this.exchangeRateService,
    this.authService,
    this.firestoreService,
    this.onToggleTheme,
  });

  final ExchangeRateService exchangeRateService;
  final AuthService? authService;
  final FirestoreService? firestoreService;
  final VoidCallback? onToggleTheme;

  @override
  State<CurrencyConverterScreen> createState() =>
      _CurrencyConverterScreenState();
}

class _CurrencyConverterScreenState extends State<CurrencyConverterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController(text: '100');

  List<SupportedCurrency> _supportedCurrencies = const <SupportedCurrency>[];
  bool _isLoadingCurrencies = true;
  String? _currenciesError;

  String _fromCurrency = 'USD';
  String _toCurrency = 'PKR';

  bool _isConverting = false;
  String? _conversionError;
  CurrencyConversionResult? _result;

  @override
  void initState() {
    super.initState();
    _loadSupportedCurrencies();
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _loadSupportedCurrencies({bool forceRefresh = false}) async {
    setState(() {
      _isLoadingCurrencies = true;
      _currenciesError = null;
    });

    try {
      final list = await widget.exchangeRateService.getSupportedCurrencies(
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;

      final availableCodes = list.map((c) => c.code).toSet();
      final nextFrom = availableCodes.contains(_fromCurrency)
          ? _fromCurrency
          : list.first.code;
      final nextTo = availableCodes.contains(_toCurrency)
          ? _toCurrency
          : (list.length > 1 ? list[1].code : list.first.code);

      setState(() {
        _supportedCurrencies = list;
        _fromCurrency = nextFrom;
        _toCurrency = nextTo;
        _isLoadingCurrencies = false;
      });
    } on ExchangeRateException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingCurrencies = false;
        _currenciesError = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoadingCurrencies = false;
        _currenciesError = 'Unable to load supported currencies.';
      });
    }
  }

  String? _validateAmount(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Please enter an amount.';
    }
    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite) {
      return 'Please enter a valid number.';
    }
    if (parsed <= 0) {
      return 'Amount must be greater than zero.';
    }
    return null;
  }

  void _swapCurrencies() {
    setState(() {
      final prev = _fromCurrency;
      _fromCurrency = _toCurrency;
      _toCurrency = prev;
      _result = null;
      _conversionError = null;
    });
  }

  Future<void> _convert({bool forceRefresh = false}) async {
    if (_isConverting) return;
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final amount = double.parse(_amountController.text.trim());
    setState(() {
      _isConverting = true;
      _conversionError = null;
    });

    try {
      final result = await widget.exchangeRateService.convert(
        amount: amount,
        fromCurrency: _fromCurrency,
        toCurrency: _toCurrency,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _result = result;
        _isConverting = false;
      });
    } on ExchangeRateException catch (e) {
      if (!mounted) return;
      setState(() {
        _isConverting = false;
        _conversionError = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isConverting = false;
        _conversionError = 'Unable to retrieve the latest exchange rate.';
      });
    }
  }

  List<String> _unsupportedSplitMateCurrencies() {
    if (_supportedCurrencies.isEmpty) return const <String>[];
    final available = _supportedCurrencies.map((c) => c.code).toSet();
    return kSupportedCurrencies
        .map((c) => c.code)
        .where((code) => !available.contains(code))
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: CommonAppBar(
        title: 'Currency Converter',
        showBackButton: false,
        showDrawerButton: widget.authService != null,
        onToggleTheme: widget.onToggleTheme,
        actions: [
          IconButton(
            tooltip: 'Refresh Rate',
            onPressed: (_isConverting || _isLoadingCurrencies)
                ? null
                : () {
                    if (_supportedCurrencies.isEmpty) {
                      _loadSupportedCurrencies(forceRefresh: true);
                    } else {
                      _convert(forceRefresh: true);
                    }
                  },
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      drawer: widget.authService == null
          ? null
          : AppNavigationDrawer(
              currentDestination: AppDrawerDestination.currencyConverter,
              authService: widget.authService!,
              firestoreService: widget.firestoreService,
            ),
      body: SafeArea(
        child: _isLoadingCurrencies
            ? const LoadingIndicator(message: 'Loading supported currencies...')
            : (_currenciesError != null
                ? Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AuthStatusBanner(
                                  message: _currenciesError!,
                                  isError: true,
                                ),
                                const SizedBox(height: 16),
                                CustomButton(
                                  label: 'Retry',
                                  icon: Icons.refresh_rounded,
                                  isOutlined: true,
                                  onPressed: () => _loadSupportedCurrencies(
                                    forceRefresh: true,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                : _buildConverterBody(theme, colorScheme)),
      ),
    );
  }

  Widget _buildConverterBody(ThemeData theme, ColorScheme colorScheme) {
    final unsupported = _unsupportedSplitMateCurrencies();
    final semantic = context.semanticColors;

    return Align(
      alignment: Alignment.topCenter,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (unsupported.isNotEmpty) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md + 2,
                    vertical: AppSpacing.md,
                  ),
                  decoration: BoxDecoration(
                    color: semantic.info.withValues(alpha: 0.08),
                    borderRadius: AppRadii.mdAll,
                    border: Border.all(
                      color: semantic.info.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 19,
                        color: semantic.info,
                      ),
                      const SizedBox(width: AppSpacing.sm + 2),
                      Expanded(
                        child: Text(
                          'Not supported by Frankfurter API: ${unsupported.join(', ')}.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurface,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Reference Currency Converter',
                          style: theme.textTheme.titleLarge,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'For informational display only. Converted amounts never alter your saved expenses, balances, or settlements.',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 18),
                        CustomTextField(
                          label: 'Amount',
                          hintText: '100.00',
                          controller: _amountController,
                          enabled: !_isConverting,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          prefixIcon: Icons.payments_outlined,
                          validator: _validateAmount,
                        ),
                        const SizedBox(height: 16),
                        DropdownButtonFormField<String>(
                          key: ValueKey('from_$_fromCurrency'),
                          initialValue: _fromCurrency,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'From Currency',
                            prefixIcon: Icon(Icons.currency_exchange_rounded),
                          ),
                          items: _supportedCurrencies
                              .map(
                                (c) => DropdownMenuItem<String>(
                                  value: c.code,
                                  child: Text(
                                    c.displayLabel,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(growable: false),
                          onChanged: _isConverting
                              ? null
                              : (value) {
                                  if (value != null) {
                                    setState(() {
                                      _fromCurrency = value;
                                      _result = null;
                                      _conversionError = null;
                                    });
                                  }
                                },
                        ),
                        const SizedBox(height: 10),
                        Center(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 10,
                              ),
                            ),
                            onPressed: _isConverting ? null : _swapCurrencies,
                            icon: const Icon(Icons.swap_vert_rounded),
                            label: const Text('Swap'),
                          ),
                        ),
                        const SizedBox(height: 10),
                        DropdownButtonFormField<String>(
                          key: ValueKey('to_$_toCurrency'),
                          initialValue: _toCurrency,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'To Currency',
                            prefixIcon: Icon(Icons.currency_exchange_rounded),
                          ),
                          items: _supportedCurrencies
                              .map(
                                (c) => DropdownMenuItem<String>(
                                  value: c.code,
                                  child: Text(
                                    c.displayLabel,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(growable: false),
                          onChanged: _isConverting
                              ? null
                              : (value) {
                                  if (value != null) {
                                    setState(() {
                                      _toCurrency = value;
                                      _result = null;
                                      _conversionError = null;
                                    });
                                  }
                                },
                        ),
                        const SizedBox(height: 20),
                        CustomButton(
                          label: 'Convert',
                          icon: Icons.sync_alt_rounded,
                          isLoading: _isConverting,
                          onPressed: _isConverting ? null : () => _convert(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (_conversionError != null) ...[
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AuthStatusBanner(
                          message: _conversionError!,
                          isError: true,
                        ),
                        const SizedBox(height: 12),
                        CustomButton(
                          label: 'Retry',
                          icon: Icons.refresh_rounded,
                          isOutlined: true,
                          onPressed: () => _convert(forceRefresh: true),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (_result != null) ...[
                const SizedBox(height: 16),
                _ConversionResultCard(result: _result!),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ConversionResultCard extends StatelessWidget {
  const _ConversionResultCard({required this.result});

  final CurrencyConversionResult result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.semanticColors;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.xl),
      decoration: BoxDecoration(
        color: semantic.heroBackground,
        borderRadius: AppRadii.xlAll,
        border: Border.all(color: semantic.heroBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (result.warningMessage != null) ...[
            AuthStatusBanner(message: result.warningMessage!, isError: true),
            const SizedBox(height: AppSpacing.md),
          ],
          Text(
            '${result.originalAmount.toStringAsFixed(2)} ${result.fromCurrency}',
            style: theme.textTheme.titleMedium?.copyWith(
              color: semantic.heroMuted,
              fontFeatures: AppTextStyles.tabularFigures,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Approximate converted value',
            style: theme.textTheme.bodySmall?.copyWith(
              color: semantic.heroMuted,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${result.convertedAmount.toStringAsFixed(2)} ${result.toCurrency}',
            style: AppTextStyles.amountHero(semantic.brandTeal),
          ),
          const SizedBox(height: AppSpacing.lg),
          Divider(color: Colors.white.withValues(alpha: 0.14)),
          const SizedBox(height: AppSpacing.md),
          SelectableText(
            'Exchange rate: 1 ${result.fromCurrency} = ${result.rate} ${result.toCurrency}',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: semantic.heroForeground,
              fontFeatures: AppTextStyles.tabularFigures,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Rate date: ${result.rateDate}${result.isFromCache ? ' (cached)' : ''}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: semantic.heroMuted,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Source: ${result.source}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: semantic.heroMuted,
            ),
          ),
        ],
      ),
    );
  }
}
