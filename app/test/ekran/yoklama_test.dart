import 'package:burda/backend.dart' as backend;
import 'package:burda/screens/checkin.dart';
import 'package:burda/screens/home.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ekran.dart';

void main() {
  loadFonts();

  group('yoklama anı', () {
    Target target() => Target(
      ssid: 'burda-007',
      pass: 'x',
      title: 'Nesnelerin İnterneti',
      room: 'B204',
      event: {
        'id': 'bugun-1',
        'courseId': 'bm305',
        'title': 'Nesnelerin İnterneti',
        'startAt': liveStart,
        'roomId': 'B204',
      },
    );
    Future<World> with_(
      void Function() device, [
      backend.SubmitResult? s,
    ]) async {
      final w = await setUpWorld();
      device();
      if (s != null) w.submit = s;
      return w;
    }

    Future<void> open(WidgetTester t, BuildContext c) async =>
        showCheckin(c, target()).ignore();
    screen(
      '20-baglaniyor',
      () => const HomeShell(),
      world: () => with_(() => deviceGives(hold: true)),
      act: open,
    );
    screen(
      '21-burda',
      () => const HomeShell(),
      world: () => with_(deviceGives),
      act: open,
    );
    screen(
      '22-makbuz-telefonda',
      () => const HomeShell(),
      world: () =>
          with_(deviceGives, backend.SubmitResult(reason: 'ağ', retry: true)),
      act: open,
    );
    screen(
      '23-listede-yok',
      () => const HomeShell(),
      world: () => with_(deviceGives, backend.SubmitResult(status: 'unlisted')),
      act: open,
    );
    screen(
      '24-bulunamadi',
      () => const HomeShell(),
      world: () => with_(() => deviceGives(found: false)),
      act: open,
    );
    screen(
      '25-reddedildi',
      () => const HomeShell(),
      world: () => with_(() => deviceGives(reason: 'event-other')),
      act: open,
    );
  });
}
