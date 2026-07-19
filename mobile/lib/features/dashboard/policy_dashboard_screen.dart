import 'package:flutter/material.dart';

/// Dashboard shown after PolicyLens has completed a policy analysis.
class PolicyDashboardScreen extends StatelessWidget {
  const PolicyDashboardScreen({
    required this.dashboard,
    required this.onStrengthSelected,
    super.key,
  });

  final PolicyDashboard dashboard;
  final ValueChanged<PolicyStrength> onStrengthSelected;

  @override
  Widget build(BuildContext context) {
    final sections = [
      _PolicyInformationCard(policy: dashboard.policy),
      _VerdictCard(verdict: dashboard.verdict),
      _StrengthsCard(
        strengths: dashboard.strengths,
        onSelected: onStrengthSelected,
      ),
      _RisksCard(risks: dashboard.risks),
      _QuestionsCard(questions: dashboard.questions),
      _MarketIntelligenceCard(intelligence: dashboard.marketIntelligence),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Policy dashboard')),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 840;
            final padding = EdgeInsets.symmetric(
              horizontal: isWide ? 40 : 20,
              vertical: 24,
            );
            return ListView(
              padding: padding,
              children: [
                Text('Your policy at a glance', style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 8),
                Text(
                  'Each finding is based on the clauses in your uploaded policy.',
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
                const SizedBox(height: 24),
                if (isWide)
                  _DashboardGrid(sections: sections)
                else
                  ...sections.expand((section) => [section, const SizedBox(height: 16)]),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DashboardGrid extends StatelessWidget {
  const _DashboardGrid({required this.sections});

  final List<Widget> sections;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 20,
      runSpacing: 20,
      children: sections
          .map(
            (section) => SizedBox(
              width: 390,
              child: section,
            ),
          )
          .toList(growable: false),
    );
  }
}

class _PolicyInformationCard extends StatelessWidget {
  const _PolicyInformationCard({required this.policy});

  final PolicyInformation policy;

  @override
  Widget build(BuildContext context) => _DashboardCard(
        title: 'Policy information',
        icon: Icons.description_outlined,
        child: Column(
          children: [
            _InformationRow(label: 'Insurer', value: policy.insurer),
            _InformationRow(label: 'Plan', value: policy.planName),
            _InformationRow(label: 'Policy number', value: policy.policyNumber),
            _InformationRow(label: 'Coverage', value: policy.coverageAmount),
            _InformationRow(label: 'Policy period', value: policy.policyPeriod),
          ],
        ),
      );
}

class _VerdictCard extends StatelessWidget {
  const _VerdictCard({required this.verdict});

  final PolicyVerdict verdict;

  @override
  Widget build(BuildContext context) {
    final color = switch (verdict.tone) {
      VerdictTone.favourable => Colors.green,
      VerdictTone.caution => Colors.orange,
      VerdictTone.unfavourable => Theme.of(context).colorScheme.error,
    };
    return _DashboardCard(
      title: 'Verdict',
      icon: Icons.fact_check_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Chip(
            avatar: Icon(Icons.circle, color: color, size: 12),
            label: Text(verdict.label),
          ),
          const SizedBox(height: 8),
          Text(verdict.summary, style: Theme.of(context).textTheme.bodyLarge),
        ],
      ),
    );
  }
}

class _StrengthsCard extends StatelessWidget {
  const _StrengthsCard({required this.strengths, required this.onSelected});

  final List<PolicyStrength> strengths;
  final ValueChanged<PolicyStrength> onSelected;

  @override
  Widget build(BuildContext context) => _DashboardCard(
        title: 'Strengths',
        icon: Icons.thumb_up_outlined,
        child: strengths.isEmpty
            ? const _EmptyState(message: 'No material strengths were identified.')
            : Column(
                children: strengths
                    .map(
                      (strength) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Semantics(
                          button: true,
                          link: true,
                          label: 'View clause for ${strength.title}',
                          child: TextButton(
                            style: TextButton.styleFrom(padding: EdgeInsets.zero),
                            onPressed: () => onSelected(strength),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(strength.title),
                            ),
                          ),
                        ),
                        subtitle: Text(strength.summary),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => onSelected(strength),
                      ),
                    )
                    .toList(growable: false),
              ),
      );
}

class _RisksCard extends StatelessWidget {
  const _RisksCard({required this.risks});

  final List<PolicyRisk> risks;

  @override
  Widget build(BuildContext context) => _DashboardCard(
        title: 'Risks to review',
        icon: Icons.warning_amber_outlined,
        child: risks.isEmpty
            ? const _EmptyState(message: 'No high-priority risks were identified.')
            : Column(
                children: risks
                    .map(
                      (risk) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.priority_high_rounded,
                          color: _riskColor(context, risk.severity),
                        ),
                        title: Text(risk.title),
                        subtitle: Text(risk.summary),
                      ),
                    )
                    .toList(growable: false),
              ),
      );
}

class _QuestionsCard extends StatelessWidget {
  const _QuestionsCard({required this.questions});

  final List<String> questions;

  @override
  Widget build(BuildContext context) => _DashboardCard(
        title: 'Questions for your insurer',
        icon: Icons.live_help_outlined,
        child: questions.isEmpty
            ? const _EmptyState(message: 'No follow-up questions were identified.')
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: questions
                    .map(
                      (question) => Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Padding(
                              padding: EdgeInsets.only(top: 3),
                              child: Icon(Icons.question_mark, size: 18),
                            ),
                            const SizedBox(width: 10),
                            Expanded(child: Text(question)),
                          ],
                        ),
                      ),
                    )
                    .toList(growable: false),
              ),
      );
}

class _MarketIntelligenceCard extends StatelessWidget {
  const _MarketIntelligenceCard({required this.intelligence});

  final MarketIntelligence intelligence;

  @override
  Widget build(BuildContext context) => _DashboardCard(
        title: 'Market intelligence',
        icon: Icons.insights_outlined,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(intelligence.summary, style: Theme.of(context).textTheme.bodyLarge),
            if (intelligence.benchmarkName != null) ...[
              const SizedBox(height: 12),
              Text(
                intelligence.benchmarkName!,
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ],
            const SizedBox(height: 12),
            Text(
              'This information is educational and is not a recommendation or advice.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      );
}

class _DashboardCard extends StatelessWidget {
  const _DashboardCard({required this.title, required this.icon, required this.child});

  final String title;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
                ],
              ),
              const SizedBox(height: 16),
              child,
            ],
          ),
        ),
      );
}

class _InformationRow extends StatelessWidget {
  const _InformationRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(label, style: Theme.of(context).textTheme.labelLarge)),
            const SizedBox(width: 16),
            Expanded(child: Text(value, textAlign: TextAlign.end)),
          ],
        ),
      );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Text(message, style: Theme.of(context).textTheme.bodyMedium);
}

class PolicyDashboard {
  const PolicyDashboard({
    required this.policy,
    required this.verdict,
    required this.strengths,
    required this.risks,
    required this.questions,
    required this.marketIntelligence,
  });

  final PolicyInformation policy;
  final PolicyVerdict verdict;
  final List<PolicyStrength> strengths;
  final List<PolicyRisk> risks;
  final List<String> questions;
  final MarketIntelligence marketIntelligence;
}

class PolicyInformation {
  const PolicyInformation({
    required this.insurer,
    required this.planName,
    required this.policyNumber,
    required this.coverageAmount,
    required this.policyPeriod,
  });

  final String insurer;
  final String planName;
  final String policyNumber;
  final String coverageAmount;
  final String policyPeriod;
}

class PolicyVerdict {
  const PolicyVerdict({required this.label, required this.summary, required this.tone});

  final String label;
  final String summary;
  final VerdictTone tone;
}

enum VerdictTone { favourable, caution, unfavourable }

class PolicyStrength {
  const PolicyStrength({required this.clauseId, required this.title, required this.summary});

  final String clauseId;
  final String title;
  final String summary;
}

class PolicyRisk {
  const PolicyRisk({required this.title, required this.summary, required this.severity});

  final String title;
  final String summary;
  final RiskSeverity severity;
}

enum RiskSeverity { low, medium, high }

class MarketIntelligence {
  const MarketIntelligence({required this.summary, this.benchmarkName});

  final String summary;
  final String? benchmarkName;
}

Color _riskColor(BuildContext context, RiskSeverity severity) => switch (severity) {
      RiskSeverity.low => Colors.green,
      RiskSeverity.medium => Colors.orange,
      RiskSeverity.high => Theme.of(context).colorScheme.error,
    };
