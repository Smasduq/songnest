import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// How long a deleted song stays recoverable before hard delete runs.
const Duration kDeleteUndoDuration = Duration(milliseconds: 6000);

class ToastMessage {
  const ToastMessage({
    required this.id,
    required this.message,
    this.onUndo,
  });

  final int id;
  final String message;
  final VoidCallback? onUndo;
}

class ToastController extends Notifier<ToastMessage?> {
  Timer? _timer;
  int _seq = 0;

  @override
  ToastMessage? build() {
    ref.onDispose(() => _timer?.cancel());
    return null;
  }

  void show(
    String message, {
    VoidCallback? onUndo,
    Duration duration = const Duration(milliseconds: 2500),
  }) {
    _timer?.cancel();
    state = ToastMessage(
      id: ++_seq,
      message: message,
      onUndo: onUndo,
    );
    _timer = Timer(duration, () {
      state = null;
    });
  }

  void dismiss() {
    _timer?.cancel();
    state = null;
  }
}

final toastProvider = NotifierProvider<ToastController, ToastMessage?>(
  ToastController.new,
);
