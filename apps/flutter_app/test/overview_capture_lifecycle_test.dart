import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/auth/overview_capture_lifecycle.dart';

void main() {
  const desktop = OverviewCaptureKey(Size(1440, 900), 1, 0);
  const resized = OverviewCaptureKey(Size(768, 900), 1, 0);
  const highDpr = OverviewCaptureKey(Size(768, 900), 2, 0);
  const updatedBackdrop = OverviewCaptureKey(Size(768, 900), 2, 1);

  test('resize, DPR, and backdrop revision each replace the visible capture',
      () async {
    var serial = 0;
    final released = <int>[];
    final captured = <OverviewCaptureKey>[];
    final lifecycle = OverviewCaptureLifecycle<int>(
      capture: (key) async {
        captured.add(key);
        return ++serial;
      },
      release: released.add,
      changed: () {},
    );

    for (final key in [desktop, resized, highDpr, updatedBackdrop]) {
      lifecycle.request(key);
      expect(lifecycle.imageFor(key), isNull,
          reason: 'A changed viewport must hide its previous image immediately.');
      await Future<void>.delayed(Duration.zero);
      expect(lifecycle.imageFor(key), serial);
    }
    expect(captured, [desktop, resized, highDpr, updatedBackdrop]);
    expect(released, [1, 2, 3]);
    expect(lifecycle.imageFor(desktop), isNull);
    lifecycle.dispose();
    expect(released, [1, 2, 3, 4]);
  });

  test('a superseded asynchronous image is released and never displayed',
      () async {
    final first = Completer<int>();
    final second = Completer<int>();
    final released = <int>[];
    final lifecycle = OverviewCaptureLifecycle<int>(
      capture: (key) => key == desktop ? first.future : second.future,
      release: released.add,
      changed: () {},
    );
    lifecycle.request(desktop);
    lifecycle.request(resized);
    first.complete(11);
    await Future<void>.delayed(Duration.zero);
    expect(lifecycle.imageFor(desktop), isNull);
    expect(lifecycle.imageFor(resized), isNull);
    expect(released, [11]);
    second.complete(12);
    await Future<void>.delayed(Duration.zero);
    expect(lifecycle.imageFor(resized), 12);
    lifecycle.dispose();
    expect(released, [11, 12]);
  });

  test('transient failure retries; outdated image stays hidden during backoff',
      () async {
    var attempts = 0;
    final released = <int>[];
    final lifecycle = OverviewCaptureLifecycle<int>(
      capture: (_) async {
        attempts++;
        if (attempts == 2) throw StateError('temporary capture failure');
        return attempts;
      },
      release: released.add,
      changed: () {},
      retryDelay: (_) => const Duration(milliseconds: 5),
    );
    lifecycle.request(desktop);
    await Future<void>.delayed(Duration.zero);
    expect(lifecycle.imageFor(desktop), 1);
    lifecycle.request(resized);
    await Future<void>.delayed(Duration.zero);
    expect(lifecycle.imageFor(resized), isNull);
    expect(released, [1]);
    lifecycle.request(resized); // A rebuild must not bypass retry backoff.
    expect(attempts, 2);
    await Future<void>.delayed(const Duration(milliseconds: 25));
    expect(attempts, 3);
    expect(lifecycle.imageFor(resized), 3);
    lifecycle.dispose();
    expect(released, [1, 3]);
  });

  test('repeated failures stop after three attempts and never show stale image',
      () async {
    var attempts = 0;
    final lifecycle = OverviewCaptureLifecycle<int>(
      capture: (_) async {
        attempts++;
        throw StateError('capture unavailable');
      },
      release: (_) {},
      changed: () {},
      retryDelay: (_) => const Duration(milliseconds: 2),
    );
    lifecycle.request(desktop);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(attempts, 3);
    expect(lifecycle.imageFor(desktop), isNull);
    lifecycle.request(desktop);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(attempts, 3);
    lifecycle.dispose();
  });

  test('navigation away disposes current image and cancels a pending retry',
      () async {
    var attempts = 0;
    final released = <int>[];
    final lifecycle = OverviewCaptureLifecycle<int>(
      capture: (key) async {
        attempts++;
        if (key == resized) throw StateError('temporary failure');
        return 7;
      },
      release: released.add,
      changed: () {},
      retryDelay: (_) => const Duration(milliseconds: 15),
    );
    lifecycle.request(desktop);
    await Future<void>.delayed(Duration.zero);
    lifecycle.request(resized);
    await Future<void>.delayed(Duration.zero);
    lifecycle.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 35));
    expect(attempts, 2);
    expect(released, [7]);
    expect(lifecycle.imageFor(desktop), isNull);
    expect(lifecycle.imageFor(resized), isNull);

    final returned = OverviewCaptureLifecycle<int>(
      capture: (_) async => 8,
      release: released.add,
      changed: () {},
    );
    returned.request(desktop);
    await Future<void>.delayed(Duration.zero);
    expect(returned.imageFor(desktop), 8);
    returned.dispose();
    expect(released, [7, 8]);
  });
}
