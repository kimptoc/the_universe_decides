import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';

import 'package:theuniversedecides/theme/app_colors.dart';

class SnackBarCustom {
  static OverlayEntry? _overlayEntry;
  static GlobalKey<_AcrylicSnackBarState>? _overlayKey;
  static String? _currentMessage;
  static VoidCallback? _currentAction;

  /// Shows [message], with a button called [actionLabel] that closes the
  /// message and runs [onAction] when both are given.
  static void buildErrorMessage(
    String message, {
    BuildContext? context,
    IconData icon = Icons.cloud_off_rounded,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final ctx = context;
    if (ctx == null) {
      return;
    }

    // The same text with an action may stand for a newer change.
    if (_currentMessage == message &&
        _currentAction == null &&
        onAction == null &&
        _overlayEntry != null) {
      return;
    }

    hideCurrentSnackBar();

    final overlay = Overlay.maybeOf(ctx, rootOverlay: true);
    if (overlay == null) {
      return;
    }

    _currentMessage = message;
    _currentAction = onAction;
    _overlayKey = GlobalKey<_AcrylicSnackBarState>();
    _overlayEntry = OverlayEntry(
      builder: (context) => _AcrylicSnackBar(
        key: _overlayKey,
        message: message,
        icon: icon,
        actionLabel: actionLabel,
        onAction: onAction == null
            ? null
            : () {
                hideCurrentSnackBar();
                onAction();
              },
        onClosed: () {
          _overlayEntry?.remove();
          _overlayEntry = null;
          _overlayKey = null;
          _currentMessage = null;
          _currentAction = null;
        },
      ),
    );

    overlay.insert(_overlayEntry!);
  }

  static void hideCurrentSnackBar() {
    _overlayKey?.currentState?.disposeTimer();
    _overlayEntry?.remove();
    _overlayEntry = null;
    _overlayKey = null;
    _currentMessage = null;
    _currentAction = null;
  }

  /// Hides the message that offers [action], if it is still showing.
  static void hideAction(VoidCallback action) {
    if (identical(_currentAction, action)) hideCurrentSnackBar();
  }
}

class _AcrylicSnackBar extends StatefulWidget {
  const _AcrylicSnackBar({
    super.key,
    required this.message,
    required this.icon,
    required this.onClosed,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final IconData icon;
  final VoidCallback onClosed;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  State<_AcrylicSnackBar> createState() => _AcrylicSnackBarState();
}

class _AcrylicSnackBarState extends State<_AcrylicSnackBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<Offset> _offset;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
    _offset = Tween(
      begin: const Offset(0, -0.25),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    _controller.forward();
    // An action needs time to be read and reached.
    _timer = Timer(Duration(seconds: widget.onAction == null ? 4 : 6), () {
      // With a screen reader on, it stays until it is used or closed.
      if (widget.onAction != null &&
          mounted &&
          MediaQuery.accessibleNavigationOf(context)) {
        return;
      }
      _close();
    });
  }

  void disposeTimer() {
    _timer?.cancel();
  }

  Future<void> _close() async {
    if (!mounted) {
      return;
    }

    _timer?.cancel();
    await _controller.reverse();
    if (mounted) {
      widget.onClosed();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final topPadding = MediaQuery.of(context).padding.top + 12;

    return SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, topPadding, 16, 0),
          child: SlideTransition(
            position: _offset,
            child: Material(
              color: Colors.transparent,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 640),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          AppColors.acrylicSurface,
                          AppColors.acrylicSurfaceStrong,
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: AppColors.acrylicBorder,
                        width: 1.1,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: AppColors.shadow,
                          blurRadius: 24,
                          offset: Offset(0, 12),
                        ),
                      ],
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: AppColors.acrylicAccent,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              widget.icon,
                              color: AppColors.whiteStrong,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              widget.message,
                              maxLines: widget.onAction == null ? null : 3,
                              overflow: widget.onAction == null
                                  ? null
                                  : TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: AppColors.whiteStrong,
                                fontWeight: FontWeight.w600,
                                height: 1.35,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (widget.onAction != null)
                            TextButton(
                              key: const Key('snack-bar-action'),
                              onPressed: widget.onAction,
                              style: TextButton.styleFrom(
                                foregroundColor: AppColors.gold1,
                                minimumSize: const Size(48, 48),
                              ),
                              child: Text(widget.actionLabel ?? ''),
                            ),
                          IconButton(
                            onPressed: _close,
                            icon: const Icon(
                              Icons.close_rounded,
                              color: AppColors.whiteStrong,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
