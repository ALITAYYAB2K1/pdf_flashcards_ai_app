import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_flashcards_ai_app/core/theme/app_theme.dart';
import 'package:pdf_flashcards_ai_app/core/utils/cloze_text.dart';

void main() {
  group('UI.md tonal tokens', () {
    test('light mode matches the contract exactly', () {
      expect(AppColors.light.bgPrimary, const Color(0xFFFBF6EC));
      expect(AppColors.light.surfaceCard, const Color(0xFFF3ECE0));
      expect(AppColors.light.surfaceElevated, const Color(0xFFEAE1D2));
      expect(AppColors.light.borderHairline, const Color(0xFFDCD2C0));
      expect(AppColors.light.inkPrimary, const Color(0xFF1F1D1A));
      expect(AppColors.light.inkSecondary, const Color(0xFF5C574F));
      expect(AppColors.light.accentPrimary, const Color(0xFF2F6B55));
      expect(AppColors.light.accentDeep, const Color(0xFF214E3E));
      expect(AppColors.light.accentTint, const Color(0xFFDCEBE4));
      expect(AppColors.light.accentOnTint, const Color(0xFF255745));
    });

    test('dark mode matches the contract exactly', () {
      expect(AppColors.dark.bgPrimary, const Color(0xFF141311));
      expect(AppColors.dark.surfaceCard, const Color(0xFF1E1C19));
      expect(AppColors.dark.surfaceElevated, const Color(0xFF282521));
      expect(AppColors.dark.borderHairline, const Color(0xFF36322D));
      expect(AppColors.dark.inkPrimary, const Color(0xFFEDE8DF));
      expect(AppColors.dark.inkSecondary, const Color(0xFFA39D92));
      expect(AppColors.dark.accentPrimary, const Color(0xFF78B89E));
      expect(AppColors.dark.accentDeep, const Color(0xFF96CEB7));
      expect(AppColors.dark.accentTint, const Color(0xFF1E332B));
      expect(AppColors.dark.accentOnTint, const Color(0xFFA7D7C3));
    });

    test('themes expose the palette and a paper scaffold', () {
      expect(AppTheme.light.extension<AppColors>(), AppColors.light);
      expect(AppTheme.dark.extension<AppColors>(), AppColors.dark);
      expect(AppTheme.light.scaffoldBackgroundColor, AppColors.light.bgPrimary);
      expect(AppTheme.dark.scaffoldBackgroundColor, AppColors.dark.bgPrimary);
      expect(AppTheme.light.colorScheme.primary, AppColors.light.accentPrimary);
      expect(AppTheme.dark.colorScheme.primary, AppColors.dark.accentPrimary);
    });

    test('accent text uses the canvas tone, never white', () {
      expect(AppColors.light.onAccent, AppColors.light.bgPrimary);
      expect(AppColors.dark.onAccent, AppColors.dark.bgPrimary);
    });
  });

  group('cloze rendering', () {
    test('front replaces every deletion with [...]', () {
      expect(
        clozePrompt('A relation is in {{3NF}} when {{X}} is a superkey.'),
        'A relation is in [...] when [...] is a superkey.',
      );
    });

    test('plain prompts pass through untouched', () {
      expect(clozePrompt('Define a lossless join.'), 'Define a lossless join.');
      expect(hasCloze('Define a lossless join.'), isFalse);
      expect(hasCloze('Define {{lossless}} join.'), isTrue);
    });

    test('back keeps answers as highlighted segments', () {
      final List<ClozePart> parts = clozeParts('Use {{BCNF}} here.');
      expect(parts.length, 3);
      expect(parts[0].text, 'Use ');
      expect(parts[0].isAnswer, isFalse);
      expect(parts[1].text, 'BCNF');
      expect(parts[1].isAnswer, isTrue);
      expect(parts[2].text, ' here.');
    });

    test('unclosed or empty markers are left untouched', () {
      expect(clozePrompt('x {{}} y'), 'x {{}} y');
      expect(clozePrompt('x {{unclosed y'), 'x {{unclosed y');
    });
  });
}
