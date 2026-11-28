import 'dart:io';

import 'package:fl_clash/common/exception.dart';
import 'package:fl_clash/common/runtime_yaml_sync.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/diy_sync.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('persists runtime YAML auto-download interval preference', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(
      container.read(runtimeYamlAutoIntervalProvider),
      RuntimeYamlAutoDownloadInterval.off,
    );
    await container
        .read(runtimeYamlAutoIntervalProvider.notifier)
        .setInterval(RuntimeYamlAutoDownloadInterval.h6);
    expect(
      container.read(runtimeYamlAutoIntervalProvider),
      RuntimeYamlAutoDownloadInterval.h6,
    );
  });

  test(
    'creates isolated owned slot, reuses it, and rolls back on failure',
    () async {
      final rootDir = await Directory.systemTemp.createTemp('diy_sync_');
      addTearDown(() => rootDir.delete(recursive: true));

      final userSub = Profile(
        id: 100,
        type: ProfileType.url,
        label: 'clash-runtime.yaml',
        url: 'https://example.com/sub',
        autoUpdateDuration: const Duration(hours: 12),
      );
      final profiles = <Profile>[userSub];
      int? currentId = userSub.id;
      int? ownedId;

      Future<String> pathFor(int id) async =>
          p.join(rootDir.path, 'profiles', '$id.yaml');

      Future<String> tempPath() async => p.join(
        rootDir.path,
        'tmp',
        'check_${DateTime.now().microsecondsSinceEpoch}.yaml',
      );

      void putProfile(Profile profile) {
        final idx = profiles.indexWhere((item) => item.id == profile.id);
        if (idx >= 0) {
          profiles[idx] = profile;
        } else {
          profiles.add(profile);
        }
      }

      Future<void> deleteProfile(int id) async {
        profiles.removeWhere((item) => item.id == id);
        final file = File(await pathFor(id));
        if (await file.exists()) {
          await file.delete();
        }
      }

      final created = await importAndActivateRuntimeYaml(
        yamlContent: 'mixed-port: 7890\nmode: rule\n',
        profiles: List.of(profiles),
        currentProfileId: currentId,
        ownedProfileId: ownedId,
        validateProfile: (_, _) async => null,
        resolveProfilePath: pathFor,
        createTempFilePath: tempPath,
        putProfile: putProfile,
        deleteProfile: deleteProfile,
        setCurrentProfileId: (id) => currentId = id,
        applyProfile: () async => true,
        saveOwnedProfileId: (id) async => ownedId = id,
      );

      expect(created.id, isNot(userSub.id));
      expect(ownedId, created.id);
      expect(currentId, created.id);
      expect(profiles, hasLength(2));
      expect(
        await File(await pathFor(created.id)).readAsString(),
        'mixed-port: 7890\nmode: rule\n',
      );

      await expectLater(
        importAndActivateRuntimeYaml(
          yamlContent: 'mixed-port: 9999\nmode: global\n',
          profiles: List.of(profiles),
          currentProfileId: currentId,
          ownedProfileId: ownedId,
          validateProfile: (_, _) async => null,
          resolveProfilePath: pathFor,
          createTempFilePath: tempPath,
          putProfile: putProfile,
          deleteProfile: deleteProfile,
          setCurrentProfileId: (id) => currentId = id,
          applyProfile: () async => false,
          saveOwnedProfileId: (id) async => ownedId = id,
        ),
        throwsA(isA<MessageException>()),
      );

      expect(currentId, created.id);
      expect(
        await File(await pathFor(created.id)).readAsString(),
        'mixed-port: 7890\nmode: rule\n',
      );
    },
  );
}
