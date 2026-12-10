import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/routes.dart';
import 'package:cake_wallet/src/screens/base_page.dart';
import 'package:cake_wallet/src/widgets/cake_image_widget.dart';
import 'package:cake_wallet/src/widgets/option_tile.dart';
import 'package:cake_wallet/view_model/support_view_model.dart';
import 'package:flutter/material.dart';

class SupportPage extends BasePage {
  SupportPage(this.supportViewModel);

  final SupportViewModel supportViewModel;

  @override
  String get title => S.current.settings_support;

  @override
  AppBarStyle get appBarStyle => AppBarStyle.regular;



  String get _imageSupportLinks => currentTheme.isDark
      ? 'assets/new-ui/icons/support_links_dark.svg'
      : 'assets/new-ui/icons/support_links.svg';

  @override
  Widget body(BuildContext context) => Center(
        child: Container(
          padding: const EdgeInsets.only(left: 16, right: 16, top: 16),
          child: Column(
            spacing: 16,
            children: [
              // Shaman: Cake Wallet's live chat and docs are removed; Shaman has no
              // support channel yet. "Other links" keeps swap and buy providers' contacts.
              Text(
                'Shaman Wallet doesn\'t have a support channel yet. For a swap or purchase, '
                'contact the provider below.',
                style: Theme.of(context).textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              OptionTile(
                image: CakeImageWidget(imageUrl: _imageSupportLinks, width: 55, height: 55),
                title: S.of(context).support_title_other_links,
                description: S.of(context).support_description_other_links,
                onPressed: () => Navigator.pushNamed(context, Routes.supportOtherLinks),
              ),
            ],
          ),
        ),
      );

}
