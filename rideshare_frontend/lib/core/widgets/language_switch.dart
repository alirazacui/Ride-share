import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../ui.dart';

/// English | اردو
class LanguageSwitch extends StatelessWidget {
  const LanguageSwitch({super.key});

  @override
  Widget build(BuildContext context) {
    Localizations.maybeLocaleOf(context); // built again when it changes
    Widget side(String name, Locale language) {
      final on = AppLanguage.locale.value == language;
      return Semantics(
        button: true,
        selected: on,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: on ? null : () => AppLanguage.choose(language),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? AppColors.primary : const Color(0x00055842),
              borderRadius: BorderRadius.circular(17),
            ),
            child: Text.asIs(
              name,
              style: AppText.labelMd.copyWith(
                color: on ? Colors.white : AppColors.primaryDeep,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.greenTint,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        textDirection: TextDirection.ltr,
        children: [
          side('English', AppLanguage.english),
          side('اردو', AppLanguage.urdu),
        ],
      ),
    );
  }
}
