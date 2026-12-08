import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';

/// Full emoji picker (WhatsApp style) used by the chat composer and by the
/// "more reactions" button on message bubbles.
///
/// * Category tabs: Recent, Smileys & People, Animals, Food, Travel,
///   Activities, Objects, Symbols, Flags.
/// * Search (button in the bottom bar), "recently used" and skin tones.
/// * Works the same on Web, Android and Windows. It only reports the picked
///   emoji; the caller decides what to do with it.
///
/// Kept in its own library on purpose: `emoji_picker_flutter` exports short
/// names such as `Config`, `Category` and `Emoji`, which would clash with the
/// app's own classes inside `chat_messages.dart`.
class EmojiPickerPanel extends StatelessWidget {
  /// Called with the picked emoji character(s).
  final ValueChanged<String> onEmojiSelected;

  /// Called when the backspace button is pressed (it is also repeated while
  /// the button is held). When null the backspace button is hidden.
  final VoidCallback? onBackspace;

  final double height;

  /// Draws the panel as a rounded, floating card (desktop / web). When false
  /// it is a flat panel docked above the keyboard area (phones).
  final bool floating;

  const EmojiPickerPanel({
    super.key,
    required this.onEmojiSelected,
    this.onBackspace,
    this.height = 320,
    this.floating = true,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final surface = scheme.surfaceContainer;
    final bar = scheme.surfaceContainerHigh;

    final picker = LayoutBuilder(
      builder: (context, constraints) {
        // ~40px per cell: 9 columns on a phone, 10 in the 420px desktop card.
        final columns = (constraints.maxWidth / 40).floor().clamp(6, 14).toInt();
        return EmojiPicker(
          onEmojiSelected: (category, emoji) => onEmojiSelected(emoji.emoji),
          onBackspacePressed: onBackspace,
          config: Config(
            height: height,
            // Hides emojis the device's font cannot draw (old Android).
            checkPlatformCompatibility: true,
            emojiViewConfig: EmojiViewConfig(
              columns: columns,
              emojiSizeMax: 28,
              backgroundColor: surface,
              verticalSpacing: 2,
              horizontalSpacing: 0,
              gridPadding: const EdgeInsets.symmetric(horizontal: 6),
              recentsLimit: 28,
              noRecents: Center(
                child: Text(
                  'No recent emojis',
                  style: TextStyle(
                    fontSize: 14,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            skinToneConfig: const SkinToneConfig(rememberSkinTone: true),
            categoryViewConfig: CategoryViewConfig(
              initCategory: Category.SMILEYS,
              backgroundColor: surface,
              indicatorColor: scheme.primary,
              iconColor: scheme.onSurfaceVariant,
              iconColorSelected: scheme.primary,
              backspaceColor: scheme.primary,
              dividerColor: scheme.outlineVariant,
            ),
            bottomActionBarConfig: BottomActionBarConfig(
              showBackspaceButton: onBackspace != null,
              backgroundColor: bar,
              buttonColor: Colors.transparent,
              buttonIconColor: scheme.onSurfaceVariant,
            ),
            searchViewConfig: SearchViewConfig(
              backgroundColor: surface,
              buttonIconColor: scheme.onSurfaceVariant,
              hintText: 'Search emoji',
              inputTextStyle: TextStyle(color: scheme.onSurface),
              hintTextStyle: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ),
        );
      },
    );

    return Material(
      color: surface,
      elevation: floating ? 6 : 0,
      shadowColor: scheme.shadow.withValues(alpha: 0.35),
      clipBehavior: Clip.antiAlias,
      shape: floating
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: scheme.outlineVariant),
            )
          : Border(top: BorderSide(color: scheme.outlineVariant)),
      child: SizedBox(height: height, child: picker),
    );
  }
}

/// Opens the full picker to choose one emoji (used for message reactions).
/// A centred dialog on wide screens (desktop / web), a bottom sheet on
/// phones. Returns the picked emoji, or null when dismissed.
Future<String?> showEmojiReactionPicker(BuildContext context) {
  final wide = MediaQuery.sizeOf(context).width >= 600;
  if (wide) {
    return showDialog<String>(
      context: context,
      barrierColor: Colors.black26,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: EmojiPickerPanel(
            height: 380,
            onEmojiSelected: (e) => Navigator.of(ctx).pop(e),
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    builder: (ctx) => SafeArea(
      top: false,
      child: EmojiPickerPanel(
        height: 320,
        floating: false,
        onEmojiSelected: (e) => Navigator.of(ctx).pop(e),
      ),
    ),
  );
}