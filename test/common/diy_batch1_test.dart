import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('TaskPool.setConcurrency', () {
    test('dynamically raises concurrency and drains queued tasks', () async {
      final pool = TaskPool(1);
      final firstGate = Completer<void>();
      final secondStarted = Completer<void>();
      final thirdStarted = Completer<void>();

      final f1 = pool.run(() async {
        await firstGate.future;
        return 1;
      });
      final f2 = pool.run(() async {
        secondStarted.complete();
        return 2;
      });
      final f3 = pool.run(() async {
        thirdStarted.complete();
        return 3;
      });

      await Future<void>.delayed(Duration.zero);
      expect(pool.activeCount, 1);
      expect(pool.pendingCount, 2);
      expect(secondStarted.isCompleted, isFalse);

      pool.setConcurrency(3);
      await Future.wait([secondStarted.future, thirdStarted.future]);
      expect(secondStarted.isCompleted, isTrue);
      expect(thirdStarted.isCompleted, isTrue);

      firstGate.complete();
      expect(await Future.wait([f1, f2, f3]), [1, 2, 3]);
      expect(pool.activeCount, 0);
      expect(pool.pendingCount, 0);
      expect(pool.idleSlots, 3);
    });
  });

  group('DiyProfileMeta and URL helpers', () {
    test('serializes and restores fields cleanly', () {
      const meta = DiyProfileMeta(
        homeUrl: 'https://panel.example.com',
        description: 'Primary node',
        userAgent: 'CustomUA/1.0',
        timeoutSeconds: 45,
        proxyMode: ProfileFetchProxyMode.clash,
        acceptInvalidCerts: true,
      );
      expect(meta.isEmpty, isFalse);
      final restored = DiyProfileMeta.fromJson(meta.toJson());
      expect(restored, meta);
      expect(const DiyProfileMeta().isEmpty, isTrue);
    });

    test('normalizes valid http/https home URLs and extracts host', () {
      expect(
        normalizeSubscriptionHomeUrl('  https://dash.example.com/user  '),
        'https://dash.example.com/user',
      );
      expect(
        normalizeSubscriptionHomeUrl('http://panel.local:8080'),
        'http://panel.local:8080',
      );
      expect(normalizeSubscriptionHomeUrl('javascript:alert(1)'), isNull);
      expect(normalizeSubscriptionHomeUrl('https://'), isNull);
      expect(normalizeSubscriptionHomeUrl('   '), isNull);

      expect(
        extractProfileHost('https://sub.airport.example:8443/api/v1?token=1'),
        'sub.airport.example',
      );
      expect(extractProfileHost(''), isNull);
    });

    test('persists meta and honors setHomeUrlIfEmpty', () async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(diyProfileMetaProvider.notifier);
      await notifier.setHomeUrlIfEmpty(10, 'https://auto.example.com');
      expect(notifier.metaFor(10).homeUrl, 'https://auto.example.com');

      // Existing manually configured homeUrl is never overwritten.
      await notifier.setHomeUrlIfEmpty(10, 'https://other.example.com');
      expect(notifier.metaFor(10).homeUrl, 'https://auto.example.com');

      await notifier.setMeta(
        10,
        notifier.metaFor(10).copyWith(description: 'Custom remark'),
      );
      expect(notifier.metaFor(10).description, 'Custom remark');

      await notifier.remove(10);
      expect(notifier.metaFor(10), const DiyProfileMeta());
    });
  });

  group('Merge target and source helpers', () {
    test(
      'skips Local-backup-* and selects all included remote sources regardless of order',
      () {
        final backup = Profile.normal(label: 'Local-backup-0');
        final local = Profile.normal(label: 'Local');
        final remoteBefore = Profile.normal(
          label: 'Before',
          url: 'https://before.example.com/sub',
        );
        final remote1 = Profile.normal(
          label: 'SubA',
          url: 'https://a.example.com/sub',
        );
        final remote2 = Profile.normal(
          label: 'SubB',
          url: 'https://b.example.com/sub',
        );
        final profiles = [backup, remoteBefore, local, remote1, remote2];

        expect(findMergeTargetIndex(profiles), 2);
        expect(findMergeTargetProfile(profiles)?.id, local.id);
        expect(isMergeSourceAt(profiles, 0), isFalse);
        expect(isMergeSourceAt(profiles, 1), isTrue);
        expect(isMergeSourceAt(profiles, 2), isFalse);
        expect(isMergeSourceAt(profiles, 3), isTrue);
        expect(isMergeSourceAt(profiles, 4), isTrue);

        final selected = selectMergeSourceProfiles(profiles, {
          remote2.id: false,
        });
        expect(selected.map((p) => p.id).toList(), [
          remoteBefore.id,
          remote1.id,
        ]);
      },
    );
  });
}
