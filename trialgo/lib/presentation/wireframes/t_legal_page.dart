// =============================================================
// FICHIER : lib/presentation/wireframes/t_legal_page.dart
// ROLE   : Mentions legales + conditions + credits
// COUCHE : Presentation > Wireframes
// =============================================================
//
// REFONTE :
// ---------
//   - PageScaffold + design system
//   - Tabs : Mentions / Conditions / Credits
//   - Typographie lisible (bodyLg pour paragraphes, headlineSm pour titres)
//   - Design minimaliste pour une page "obligatoire"
// =============================================================

import 'package:flutter/material.dart';

import 'package:trialgo/core/design_system/tokens/colors.dart';
import 'package:trialgo/core/design_system/tokens/spacing.dart';
import 'package:trialgo/core/design_system/tokens/typography.dart';
import 'package:trialgo/presentation/widgets/core/page_scaffold.dart';
import 'package:trialgo/presentation/wireframes/t_locale.dart';


class TLegalPage extends StatelessWidget {
  const TLegalPage({super.key});

  @override
  Widget build(BuildContext context) {
    final tr = TLocale.of(context);
    return DefaultTabController(
      length: 3,
      child: PageScaffold(
        title: tr('legal.title_refonte'),
        child: Column(
          children: [
            // Tabs.
            _buildTabs(context),
            // Contenu.
            Expanded(
              child: TabBarView(
                children: [
                  _tabContent(context, _LegalContent.mentions),
                  _tabContent(context, _LegalContent.conditions),
                  _tabContent(context, _LegalContent.credits),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabs(BuildContext context) {
    final colors = TColors.of(context);
    final tr = TLocale.of(context);
    return Container(
      color: Colors.transparent,
      child: TabBar(
        indicatorColor: TColors.primary,
        indicatorSize: TabBarIndicatorSize.label,
        labelColor: colors.textPrimary,
        unselectedLabelColor: colors.textTertiary,
        labelStyle: TTypography.titleSm(),
        tabs: [
          Tab(text: tr('legal.tab_mentions')),
          Tab(text: tr('legal.tab_conditions')),
          Tab(text: tr('legal.tab_credits')),
        ],
      ),
    );
  }

  Widget _tabContent(BuildContext context, _LegalContent content) {
    final colors = TColors.of(context);
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(
        horizontal: TSpacing.xxl,
        vertical: TSpacing.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: content.sections.map((s) {
          return Padding(
            padding: const EdgeInsets.only(bottom: TSpacing.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.title,
                  style: TTypography.headlineSm(color: colors.textPrimary),
                ),
                const SizedBox(height: TSpacing.sm),
                Text(
                  s.body,
                  style: TTypography.bodyLg(color: colors.textSecondary),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }
}


// =============================================================
// CONTENU STATIQUE (3 onglets)
// =============================================================
//
// Texte aligne sur la politique de confidentialite publiee
// (https://mixalgo.com/confidentialite, source dans
// playstore/politique-de-confidentialite.md) et sur la section
// « Securite des donnees » declaree a Google Play. Les trois doivent
// dire la MEME chose : une contradiction entre l'app et la fiche est
// un motif de refus ou de retrait.
//
// L'ancienne version (placeholder de maquette) annoncait une
// « societe TRIALGO », des adresses @trialgo.com qui ne nous
// appartiennent pas, un hebergement chez Supabase (abandonne) et une
// app « destinee aux enfants des 6 ans » -- ce qui aurait soumis
// l'app a la politique Familles de Google. Le public retenu est
// 13 ans et plus (decision Algomaat, 2026-12-13).
// =============================================================

class _Section {
  final String title;
  final String body;
  const _Section(this.title, this.body);
}

class _LegalContent {
  final List<_Section> sections;
  const _LegalContent(this.sections);

  static const mentions = _LegalContent([
    _Section(
      "Éditeur",
      "MIXALGO est édité par Algomaat. "
          "Contact : contact@mixalgo.com",
    ),
    _Section(
      "Hébergement",
      "Les comptes et la progression sont hébergés sur les serveurs "
          "de Contabo GmbH, en Allemagne (Union européenne). "
          "L'application est distribuée sur mixalgo.com et Google Play.",
    ),
    _Section(
      "Propriété du contenu",
      "Les illustrations, les textes et le code de cette application "
          "sont la propriété de leur éditeur. Toute reproduction sans "
          "autorisation est interdite.",
    ),
  ]);

  static const conditions = _LegalContent([
    _Section(
      "Utilisation",
      "MIXALGO s'adresse aux personnes de 13 ans et plus. Les plus "
          "jeunes peuvent jouer avec le compte d'un adulte, sous sa "
          "responsabilité.",
    ),
    _Section(
      "Données personnelles",
      "Nous gardons uniquement ce dont le jeu a besoin : ton adresse "
          "e-mail, ton pseudo et ta progression. Rien n'est vendu ni "
          "partagé à des fins publicitaires, et l'application ne "
          "contient ni publicité ni mesure d'audience. Détails : "
          "mixalgo.com/confidentialite",
    ),
    _Section(
      "Suppression du compte",
      "Tu peux supprimer ton compte à tout moment : Paramètres, puis "
          "« Supprimer mon compte », ou sur mixalgo.com/supprimer-mon-compte. "
          "Tes données sont effacées immédiatement ; les sauvegardes du "
          "serveur qui les contiendraient encore disparaissent sous 30 jours.",
    ),
    _Section(
      "Contact",
      "Pour toute question sur tes données ou sur le jeu : "
          "contact@mixalgo.com",
    ),
  ]);

  static const credits = _LegalContent([
    _Section(
      "Création",
      "MIXALGO est une création d'Algomaat : règles du jeu, "
          "illustrations et application.",
    ),
    _Section(
      "Polices",
      "Les polices de caractères sont distribuées sous licence "
          "SIL Open Font License, via Google Fonts.",
    ),
  ]);
}
