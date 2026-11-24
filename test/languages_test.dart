import 'dart:io';

import 'package:app4training/background/background_test.dart';
import 'package:app4training/data/exceptions.dart';
import 'package:app4training/data/globals.dart';
import 'package:app4training/data/language_downloader.dart';
import 'package:app4training/features/perf/perf_logger.dart';
import 'package:dio/dio.dart';
import 'package:file/chroot.dart';
import 'package:file/local.dart';
import 'package:file/memory.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod/misc.dart' show ProviderException;
import 'package:flutter_test/flutter_test.dart';
import 'package:app4training/data/languages.dart';
import 'package:path/path.dart' as path;

import 'perf_logger_test.dart' show readRecords, startLogger;
// ignore: implementation_imports, invalid_use_of_internal_member
import 'package:riverpod/src/framework.dart' show $RefArg;

/// For testing the LanguageController: Simulate essential behavior
/// without needing access to device file system etc.
///
/// By default (downloadLanguages = null), a language is downloaded initially.
/// For other behavior set downloadedLanguages to [] or a set of languages.
class TestLanguageController extends LanguageController {
  final List<String>? _downloadedLanguages;
  final Map<String, Page> _pages; // map of pages that are available
  final bool _initReturns;
  TestLanguageController({
    List<String>? downloadedLanguages,
    Map<String, Page> pages = const {},
    initReturns = false,
  }) : _downloadedLanguages = downloadedLanguages,
       _pages = pages,
       _initReturns = initReturns;

  @override
  Language build() {
    // In v3 family arg is passed via constructor in normal use,
    // but overrideWith() creates the notifier without the arg.
    // Access it from the provider element via ref.$arg.
    languageCode = ref.$arg as String;
    bool downloaded = true;
    if (_downloadedLanguages != null) {
      downloaded = _downloadedLanguages.contains(languageCode);
    }
    return Language(
      downloaded ? languageCode : '',
      _pages,
      const [],
      const {},
      '',
      DateTime.utc(2023),
    );
  }

  @override
  Future<bool> download() async {
    state = Language(
      languageCode,
      _pages,
      const [],
      const {},
      '',
      DateTime.now().toUtc(),
    );
    return true;
  }

  @override
  Future<void> deleteResources() async {
    state = Language('', const {}, const [], const {}, '', DateTime.utc(2023));
  }

  @override
  Future<bool> init() async {
    return _initReturns;
  }

  /// The state built in [build] already says whether we're downloaded,
  /// so there is nothing to look up on a (non-existing) file system.
  @override
  Future<bool> lazyInit() async {
    return state.downloaded;
  }
}

/// Create a test file system which simulates that the specified languages
/// are downloaded. This is simulated in a very basic way:
/// Only structure/contents.json is existing (with dummy contents)
/// But that's enough for Languages.lazyInit()
Future<MemoryFileSystem> createBasicFileSystem(
  List<String> downloadedLangs,
) async {
  var fileSystem = MemoryFileSystem();
  for (final lang in downloadedLangs) {
    await fileSystem
        .directory('assets-$lang/html-$lang-main/structure')
        .create(recursive: true);
    String jsonPath = 'assets-$lang/html-$lang-main/structure/contents.json';
    var contentsJson = fileSystem.file(jsonPath);
    await contentsJson.writeAsString('{}');
  }
  return fileSystem;
}

void main() {
  test('Test init() when no files are there', () async {
    final fileSystem = MemoryFileSystem();
    final fakeDownloader = FakeLanguageDownloader(fileSystem: fileSystem);
    final ref = ProviderContainer(
      overrides: [
        fileSystemProvider.overrideWith((ref) => fileSystem),
        languageDownloaderProvider.overrideWithValue(fakeDownloader),
      ],
    );
    final frTest = ref.read(languageProvider('fr').notifier);
    expect(await frTest.init(), false);
    expect(frTest.state.downloaded, false);
    // init() shouldn't start a download
    expect(fakeDownloader.downloadCalls, 0);
  });

  test('Test lazyInit() when no files are there', () async {
    final fileSystem = MemoryFileSystem();
    final fakeDownloader = FakeLanguageDownloader(fileSystem: fileSystem);
    final ref = ProviderContainer(
      overrides: [
        fileSystemProvider.overrideWith((ref) => fileSystem),
        languageDownloaderProvider.overrideWithValue(fakeDownloader),
      ],
    );
    final frTest = ref.read(languageProvider('fr').notifier);
    expect(await frTest.lazyInit(), false);
    expect(frTest.state.downloaded, false);
  });

  test('Test that download() starts the download', () async {
    final fileSystem = MemoryFileSystem();
    final fakeDownloader = FakeLanguageDownloader(fileSystem: fileSystem);
    final ref = ProviderContainer(
      overrides: [
        fileSystemProvider.overrideWith((ref) => fileSystem),
        languageDownloaderProvider.overrideWithValue(fakeDownloader),
      ],
    );
    final frTest = ref.read(languageProvider('fr').notifier);

    // as we're faking, the language won't be available after download
    expect(await frTest.download(), false);
    // Verify that download got started
    expect(fakeDownloader.downloadCalls, 1);
    expect(fakeDownloader.deleteCalls, 0);
  });

  test('Test failing download', () async {
    final fileSystem = MemoryFileSystem();
    final fakeDownloader = FakeLanguageDownloader(
      fileSystem: fileSystem,
      throwOnDownload: true,
    );
    final ref = ProviderContainer(
      overrides: [
        fileSystemProvider.overrideWith((ref) => fileSystem),
        languageDownloaderProvider.overrideWithValue(fakeDownloader),
      ],
    );
    final frTest = ref.read(languageProvider('fr').notifier);

    expect(await frTest.download(), false);
    // download shouldn't throw (if it would the test would fail)
    expect(fakeDownloader.downloadCalls, 1);
  });

  group('Test correct behavior after downloading', () {
    group('Test error handling of incorrect files / structure', () {
      test('Test error handling when no files can be found at all', () async {
        final fileSystem = MemoryFileSystem();
        final ref = ProviderContainer(
          overrides: [
            fileSystemProvider.overrideWith((ref) => fileSystem),
            languageDownloaderProvider.overrideWithValue(
              FakeLanguageDownloader(fileSystem: fileSystem),
            ),
          ],
        );
        final deTest = ref.read(languageProvider('de').notifier);

        expect(await deTest.init(), false);
        expect(deTest.state.downloaded, false);
      });

      test('Test error handling when structure is inconsistent', () async {
        var fileSystem = MemoryFileSystem();
        await fileSystem
            .directory('assets-de/html-de-main/structure')
            .create(recursive: true);
        var contentsJson = fileSystem.file(
          'assets-de/html-de-main/structure/contents.json',
        );
        await contentsJson.writeAsString('invalid');

        final ref = ProviderContainer(
          overrides: [
            fileSystemProvider.overrideWith((ref) => fileSystem),
            languageDownloaderProvider.overrideWithValue(
              FakeLanguageDownloader(fileSystem: fileSystem),
            ),
          ],
        );
        final deTest = ref.read(languageProvider('de').notifier);
        expect(await deTest.init(), false);
        expect(deTest.state.downloaded, false);
      });

      test('A missing files/ dir should be no problem', () async {
        // We construct a file system in memory with structure/contents.json
        // filled correctly but where HTML files and the files/ dir are missing
        var fileSystem = MemoryFileSystem();
        await fileSystem
            .directory('assets-de/html-de-main/structure')
            .create(recursive: true);
        var readFileSystem = ChrootFileSystem(
          const LocalFileSystem(),
          path.canonicalize('test/'),
        );
        String jsonPath = 'assets-de/html-de-main/structure/contents.json';
        var contentsJson = fileSystem.file(jsonPath);
        await contentsJson.writeAsString(
          await readFileSystem.file(jsonPath).readAsString(),
        );

        final ref = ProviderContainer(
          overrides: [
            fileSystemProvider.overrideWith((ref) => fileSystem),
            languageDownloaderProvider.overrideWithValue(
              FakeLanguageDownloader(fileSystem: fileSystem),
            ),
          ],
        );

        // init() should work (even if expected HTML files are missing)
        final deTest = ref.read(languageProvider('de').notifier);
        expect(await deTest.init(), true);
        expect(deTest.state.downloaded, true);
        expect(
          deTest.state.downloadTimestamp.compareTo(DateTime(2023)),
          greaterThan(0),
        );
      });
    });

    test('Test lazyInit() when language is available', () async {
      // We construct a file system in memory with structure/contents.json
      final fileSystem = await createBasicFileSystem(['de']);
      final ref = ProviderContainer(
        overrides: [
          fileSystemProvider.overrideWith((ref) => fileSystem),
          languageDownloaderProvider.overrideWithValue(
            FakeLanguageDownloader(fileSystem: fileSystem),
          ),
        ],
      );

      expect(await ref.read(languageProvider('de').notifier).lazyInit(), true);
      final deStatus = ref.read(languageProvider('de'));
      expect(deStatus.downloaded, true);
      expect(deStatus.path, equals('assets-de/html-de-main'));
      expect(
        deStatus.downloadTimestamp.compareTo(DateTime(2023)),
        greaterThan(0),
      );
    });

    test('Test everything with real content from test/assets-de/', () async {
      final fileSystem = ChrootFileSystem(
        const LocalFileSystem(),
        path.canonicalize('test/'),
      );
      final ref = ProviderContainer(
        overrides: [
          fileSystemProvider.overrideWith((ref) => fileSystem),
          languageDownloaderProvider.overrideWithValue(
            FakeLanguageDownloader(fileSystem: fileSystem),
          ),
        ],
      );

      final deTest = ref.read(languageProvider('de').notifier);
      expect(await deTest.init(), true);

      // Loads Gottes_Geschichte_(fünf_Finger).html
      String content = await ref.read(
        pageContentProvider((
          name: "God's_Story_(five_fingers)",
          langCode: 'de',
        )).future,
      );

      expect(content, startsWith('<h1>Gottes Geschichte'));
      // Pictures stay references to their files: HtmlView loads them from
      // there (embedding them made rendering the page much slower)
      expect(content, contains('src="files/Hand_4.png"'));
      expect(content, isNot(contains('src="data:')));
      // Missing image files don't change anything either
      expect(content, contains('src="files/Hand_5.png"'));
      // PDF should be available
      expect(
        deTest.state.pages['Forgiving_Step_by_Step']?.pdfPath,
        equals('assets-de/pdf-de-main/Schritte_der_Vergebung.pdf'),
      );
      // This PDF is missing
      expect(deTest.state.pages['MissingTest']?.pdfPath, isNull);

      // Test Languages.getPageTitles()
      expect(
        deTest.state.getPageTitles().values,
        orderedEquals(const [
          'Gottes Geschichte (fünf Finger)',
          'Schritte der Vergebung',
          'MissingTest',
        ]),
      );
      expect(deTest.state.path, equals('assets-de/html-de-main'));

      // Test some error handling
      // Trigger evaluation and wait for async to complete
      ref.read(pageContentProvider((name: 'MissingTest', langCode: 'de')));
      ref.read(pageContentProvider((name: 'Invalid', langCode: 'de')));
      await Future<void>.delayed(const Duration(milliseconds: 500));

      final missingResult = ref.read(
        pageContentProvider((name: 'MissingTest', langCode: 'de')),
      );
      expect(missingResult.hasError, true);
      // In Riverpod v3, errors are wrapped in ProviderException
      var error = missingResult.error;
      if (error is ProviderException) error = error.exception;
      expect(error, isA<LanguageCorruptedException>());
      expect(
        (error as LanguageCorruptedException).exception,
        isA<PathNotFoundException>(),
      );

      final invalidResult = ref.read(
        pageContentProvider((name: 'Invalid', langCode: 'de')),
      );
      expect(invalidResult.hasError, true);
      error = invalidResult.error;
      if (error is ProviderException) error = error.exception;
      expect(error, isA<PageNotFoundException>());
    });
  });

  test('page.loadContent spans tell apart why loading a page failed', () async {
    final perfFileSystem = startLogger();
    addTearDown(PerfLogger.reset);
    final fileSystem = ChrootFileSystem(
      const LocalFileSystem(),
      path.canonicalize('test/'),
    );
    final ref = ProviderContainer(
      overrides: [
        fileSystemProvider.overrideWith((ref) => fileSystem),
        languageDownloaderProvider.overrideWithValue(
          FakeLanguageDownloader(fileSystem: fileSystem),
        ),
      ],
    );
    expect(await ref.read(languageProvider('de').notifier).init(), true);

    for (final name in ['Invalid', 'MissingTest']) {
      await expectLater(
        ref.read(pageContentProvider((name: name, langCode: 'de')).future),
        throwsA(anything),
      );
    }
    await PerfLogger.flush();

    final spans =
        (await readRecords(
          perfFileSystem,
        )).where((r) => r['name'] == 'page.loadContent').toList();
    expect(spans, hasLength(2));
    expect(spans[0]['errorType'], 'PageNotFoundException');
    expect(spans[0].containsKey('errorCause'), false);
    expect(spans[1]['errorType'], 'LanguageCorruptedException');
    expect(spans[1]['errorCause'], 'PathNotFoundException');
  });

  test('Test languageSizeProvider and diskUsageProvider', () async {
    final fileSystem = ChrootFileSystem(
      const LocalFileSystem(),
      path.canonicalize('test/'),
    );
    final ref = ProviderContainer(
      overrides: [
        fileSystemProvider.overrideWith((ref) => fileSystem),
        languageDownloaderProvider.overrideWithValue(
          FakeLanguageDownloader(fileSystem: fileSystem),
        ),
      ],
    );

    // Sizes are only calculated for languages that are actually loaded
    expect(await ref.read(languageSizeProvider('de').future), 0);
    expect(await ref.read(languageProvider('de').notifier).init(), true);
    expect(await ref.read(languageSizeProvider('de').future), 147);

    // German is the only language in test/, so it makes up the whole usage
    expect(await ref.read(diskUsageProvider.future), 147);
  });

  test('Test calculateMemoryUsage on a missing directory', () async {
    final fileSystem = MemoryFileSystem();
    expect(await calculateMemoryUsage(fileSystem.directory('nothing-here')), 0);
  });

  test('Test countDownloadedLanguagesProvider', () {
    final ref = ProviderContainer(
      overrides: [
        languageProvider.overrideWith2(
          (langCode) =>
              TestLanguageController(downloadedLanguages: ['de', 'fr', 'en']),
        ),
      ],
    );
    expect(ref.read(countDownloadedLanguagesProvider), 3);
  });

  group('A download killed between its two renames (e.g. by iOS expiring '
      'the background task) restores the previous version', () {
    /// German was moved to assets-de.old, but staging never replaced it
    Future<ProviderContainer> interruptedSwap() async {
      final fileSystem = await createTestFileSystem();
      await fileSystem.directory('assets-de').rename('assets-de.old');
      return ProviderContainer(
        overrides: [
          fileSystemProvider.overrideWith((ref) => fileSystem),
          languageDownloaderProvider.overrideWithValue(
            LanguageDownloaderImpl(
              root: '',
              dio: Dio(),
              fileSystem: fileSystem,
            ),
          ),
        ],
      );
    }

    test('lazyInit()', () async {
      final ref = await interruptedSwap();
      expect(await ref.read(languageProvider('de').notifier).lazyInit(), true);
      expect(ref.read(languageProvider('de')).downloaded, true);
      expect(
        await ref.read(fileSystemProvider).directory('assets-de.old').exists(),
        false,
      );
    });

    test('init()', () async {
      final ref = await interruptedSwap();
      expect(await ref.read(languageProvider('de').notifier).init(), true);
      expect(ref.read(languageProvider('de')).downloaded, true);
    });
  });
}
