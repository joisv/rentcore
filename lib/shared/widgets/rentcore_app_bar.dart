import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/constants/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import 'responsive_layout.dart';

/// Standardized tactile back button for the RentCore application.
/// Provides a consistent 18dp iOS-style chevron with standard Obsidian coloring.
class RentCoreBackButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final Color? color;

  const RentCoreBackButton({
    super.key,
    this.onPressed,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(
        Icons.arrow_back_ios_new_rounded,
        size: 18,
        color: color ?? AppColors.obsidian,
      ),
      tooltip: 'Kembali',
      onPressed: onPressed ?? () => Navigator.maybePop(context),
    );
  }
}

/// Standardized AppBar component for the RentCore application.
///
/// Features:
/// - Fixed standard height (56dp + bottom widget height)
/// - Unified 17dp w800 Obsidian typography with -0.3 letter spacing
/// - Zero elevation and surface tint shifting
/// - Consistent iOS-style back navigation chevron
/// - Optional subtle bottom border for clean surface separation
class RentCoreAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String? title;
  final Widget? titleWidget;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;
  final bool automaticallyImplyLeading;
  final Widget? leading;
  final VoidCallback? onBackPressed;
  final Color backgroundColor;
  final bool showBottomBorder;
  final bool centerTitle;

  const RentCoreAppBar({
    super.key,
    this.title,
    this.titleWidget,
    this.actions,
    this.bottom,
    this.automaticallyImplyLeading = true,
    this.leading,
    this.onBackPressed,
    this.backgroundColor = AppColors.surface,
    this.showBottomBorder = false,
    this.centerTitle = false,
  }) : assert(title != null || titleWidget != null || bottom != null, 'Either title, titleWidget, or bottom must be provided');

  @override
  Size get preferredSize => Size.fromHeight(
        kToolbarHeight + (bottom?.preferredSize.height ?? 0.0),
      );

  @override
  Widget build(BuildContext context) {
    final ModalRoute<dynamic>? parentRoute = ModalRoute.of(context);
    final bool isSplitDetail = ResponsiveNavigationScope.isSplitDetailOf(
      context,
    );
    // In tablet split detail, root pane routes have isFirst == true (no back
    // button), while pushed submenu routes inside the right-pane Navigator
    // show the back button to return to their submenu list.
    final bool canPop =
        (parentRoute?.canPop ?? false) &&
        (!isSplitDetail || !(parentRoute?.isFirst ?? true));

    Widget? leadingWidget = leading;
    if (leadingWidget == null && automaticallyImplyLeading && canPop) {
      leadingWidget = RentCoreBackButton(onPressed: onBackPressed);
    }

    final effectiveTitleWidget = titleWidget ??
        (title != null
            ? Text(
                title!,
                style: Theme.of(context).appBarTheme.titleTextStyle ??
                    AppTextStyles.pageHeader,
              )
            : null);

    return Container(
      decoration: BoxDecoration(
        color: backgroundColor,
        border: showBottomBorder
            ? const Border(
                bottom: BorderSide(
                  color: AppColors.borderSubtle,
                  width: 1.0,
                ),
              )
            : null,
      ),
      child: AppBar(
        title: effectiveTitleWidget,
        centerTitle: centerTitle,
        backgroundColor: Colors.transparent,
        // Inner AppBar is transparent over Container(color: backgroundColor);
        // without an explicit overlay style Flutter infers Brightness.dark and
        // paints invisible white status-bar icons on light headers.
        systemOverlayStyle:
            ThemeData.estimateBrightnessForColor(backgroundColor) ==
                    Brightness.dark
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        automaticallyImplyLeading: false,
        leading: leadingWidget,
        actions: actions,
        bottom: bottom,
      ),
    );
  }
}
