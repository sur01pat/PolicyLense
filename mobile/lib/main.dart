import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'features/dashboard/policy_dashboard_screen.dart';
import 'features/upload/policy_upload_screen.dart';

const _defaultApiBaseUrl = String.fromEnvironment(
  'POLICYLENS_API_BASE_URL',
  defaultValue: 'http://localhost:8000',
);

void main() {
  final apiBaseUri = Uri.parse(_defaultApiBaseUrl);
  runApp(PolicyLensApp(apiBaseUri: apiBaseUri));
}

class PolicyLensApp extends StatelessWidget {
  const PolicyLensApp({required this.apiBaseUri, super.key});

  final Uri apiBaseUri;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'PolicyLens',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorSchemeSeed: const Color(0xff155eef),
          useMaterial3: true,
        ),
        home: Builder(
          builder: (homeContext) => PolicyUploadScreen(
            repository: ApiPolicyRepository(baseUri: apiBaseUri),
            onUploadCompleted: (policy) => Navigator.of(homeContext).push(
              MaterialPageRoute<void>(
                builder: (_) => _AnalysisLoader(
                  apiBaseUri: apiBaseUri,
                  documentId: policy.documentId,
                ),
              ),
            ),
          ),
        ),
      );
}

class _AnalysisLoader extends StatefulWidget {
  const _AnalysisLoader({required this.apiBaseUri, required this.documentId});

  final Uri apiBaseUri;
  final String documentId;

  @override
  State<_AnalysisLoader> createState() => _AnalysisLoaderState();
}

class _AnalysisLoaderState extends State<_AnalysisLoader> {
  late Future<PolicyDashboard> _analysis;

  @override
  void initState() {
    super.initState();
    _analysis = _loadAnalysis();
  }

  Future<PolicyDashboard> _loadAnalysis() async {
    final response = await http
        .post(
          widget.apiBaseUri.resolve('/analyze'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({'document_id': widget.documentId}),
        )
        .timeout(const Duration(seconds: 60));
    if (response.statusCode != 200) throw _ApiException.fromResponse(response);
    return _DashboardDecoder.parse(response.body);
  }

  void _retry() => setState(() => _analysis = _loadAnalysis());

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Analysing policy')),
        body: FutureBuilder<PolicyDashboard>(
          future: _analysis,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              final message = snapshot.error is _ApiException
                  ? (snapshot.error as _ApiException).message
                  : 'Analysis could not be completed. Please try again.';
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.error_outline, size: 48),
                      const SizedBox(height: 16),
                      Text(message, textAlign: TextAlign.center),
                      const SizedBox(height: 20),
                      FilledButton(onPressed: _retry, child: const Text('Try again')),
                    ],
                  ),
                ),
              );
            }
            return PolicyDashboardScreen(
              dashboard: snapshot.requireData,
              onStrengthSelected: _showClauseExplanation,
            );
          },
        ),
      );

  Future<void> _showClauseExplanation(PolicyStrength strength) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (context) => _ClauseExplanationSheet(
          apiBaseUri: widget.apiBaseUri,
          documentId: widget.documentId,
          clauseId: strength.clauseId,
        ),
      );
}

class _ClauseExplanationSheet extends StatefulWidget {
  const _ClauseExplanationSheet({
    required this.apiBaseUri,
    required this.documentId,
    required this.clauseId,
  });

  final Uri apiBaseUri;
  final String documentId;
  final String clauseId;

  @override
  State<_ClauseExplanationSheet> createState() => _ClauseExplanationSheetState();
}

class _ClauseExplanationSheetState extends State<_ClauseExplanationSheet> {
  late Future<Map<String, dynamic>> _explanation;

  @override
  void initState() {
    super.initState();
    _explanation = _loadExplanation();
  }

  Future<Map<String, dynamic>> _loadExplanation() async {
    final response = await http
        .post(
          widget.apiBaseUri.resolve('/explain-clause'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({'document_id': widget.documentId, 'clause_id': widget.clauseId}),
        )
        .timeout(const Duration(seconds: 45));
    if (response.statusCode != 200) throw _ApiException.fromResponse(response);
    final json = jsonDecode(response.body);
    if (json is! Map<String, dynamic>) throw const FormatException('Invalid explanation response');
    return json;
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: FutureBuilder<Map<String, dynamic>>(
            future: _explanation,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const SizedBox(height: 180, child: Center(child: CircularProgressIndicator()));
              }
              if (snapshot.hasError) {
                return SizedBox(
                  height: 180,
                  child: Center(
                    child: FilledButton(
                      onPressed: () => setState(() => _explanation = _loadExplanation()),
                      child: const Text('Retry explanation'),
                    ),
                  ),
                );
              }
              final explanation = snapshot.requireData;
              return SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Clause explanation', style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 16),
                    Text(explanation['plain_language'] as String),
                    const SizedBox(height: 16),
                    Text('Practical effect', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 6),
                    Text(explanation['practical_effect'] as String),
                    if (explanation['uncertainty'] case final String uncertainty) ...[
                      const SizedBox(height: 16),
                      Text('Uncertainty', style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 6),
                      Text(uncertainty),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      );
}

class _DashboardDecoder {
  static PolicyDashboard parse(String responseBody) {
    final json = jsonDecode(responseBody);
    if (json is! Map<String, dynamic>) throw const FormatException('Invalid analysis response');
    final strengths = _findings(json['strengths']);
    final risks = _findings(json['risks']);
    return PolicyDashboard(
      policy: const PolicyInformation(
        insurer: 'See uploaded policy',
        planName: 'See uploaded policy',
        policyNumber: 'See uploaded policy',
        coverageAmount: 'See uploaded policy',
        policyPeriod: 'See uploaded policy',
      ),
      verdict: PolicyVerdict(
        label: 'AI policy summary',
        summary: json['summary'] as String? ?? 'No summary was returned.',
        tone: risks.isEmpty ? VerdictTone.favourable : VerdictTone.caution,
      ),
      strengths: strengths
          .map(
            (item) => PolicyStrength(
              clauseId: (item['cited_clause_ids'] as List).first as String,
              title: item['title'] as String,
              summary: item['summary'] as String,
            ),
          )
          .toList(growable: false),
      risks: risks
          .map(
            (item) => PolicyRisk(
              title: item['title'] as String,
              summary: item['summary'] as String,
              severity: RiskSeverity.medium,
            ),
          )
          .toList(growable: false),
      questions: (json['questions'] as List? ?? const []).whereType<String>().toList(),
      marketIntelligence: const MarketIntelligence(
        summary: 'Analysis is based only on this uploaded policy, not external market data.',
      ),
    );
  }

  static List<Map<String, dynamic>> _findings(Object? value) => (value as List? ?? const [])
      .whereType<Map<String, dynamic>>()
      .where((item) => item['title'] is String && item['summary'] is String)
      .where((item) => item['cited_clause_ids'] is List && (item['cited_clause_ids'] as List).isNotEmpty)
      .toList(growable: false);
}

class _ApiException implements Exception {
  const _ApiException(this.message);

  final String message;

  factory _ApiException.fromResponse(http.Response response) {
    try {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final detail = body['detail'];
      if (detail is String && detail.isNotEmpty) return _ApiException(detail);
    } on FormatException {
      // The fallback below is safe for malformed/non-JSON error responses.
    }
    return const _ApiException('The server could not complete this request.');
  }
}
