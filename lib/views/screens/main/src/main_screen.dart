import '/views/screens/chat/attach_recovery.dart';
import '/utils/src/browser_back.dart';
import '/views/lazy_screens.dart';
import '/views/components/src/show_dialog.dart';
import 'route_screen.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:iconsax/iconsax.dart';
import 'package:leadcapture/services/others/src/menu_service.dart';
import 'package:leadcapture/views/screens/calendar/form/event_view.dart';
import '/constants/constants.dart';
import '/models/models.dart';
import '/utils/utils.dart';
import '/views/views.dart';
import '/services/services.dart';
part 'mobile_main_screen.dart';
part 'desktop_main_screen.dart';
part 'shell_navigator.dart';

class MainScreen extends StatelessWidget {
  final bool isAdmin;
  final String? selectedMenu;
  final String? selectedChatUid;

  /// Detail panel (task / lead / event ...) to open on top of the shell once
  /// it is ready, e.g. when the app is opened by tapping a push notification.
  final Future<Widget?> Function()? initialDetail;
  const MainScreen({
    super.key,
    required this.isAdmin,
    this.selectedMenu,
    this.selectedChatUid,
    this.initialDetail,
  });

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    if (kIsMobile || width < 1000) {
      return MobileMainScreen(isAdmin: isAdmin);
    } else {
      return DesktopMainScreen(
        isAdmin: isAdmin,
        selectedMenu: selectedMenu,
        selectedChatUid: selectedChatUid,
        initialDetail: initialDetail,
      );
    }
  }
}