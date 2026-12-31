import 'package:app4training/background/background_result.dart';
import 'package:app4training/data/exceptions.dart';
import 'package:app4training/data/globals.dart';
import 'package:app4training/l10n/generated/app_localizations.dart';
import 'package:app4training/l10n/l10n.dart';
import 'package:app4training/widgets/error_message.dart';
import 'package:app4training/widgets/html_view.dart';
import 'package:app4training/features/perf/perf_logger.dart';
import 'package:app4training/features/share/share_button.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' show join;
import 'package:riverpod/misc.dart' show ProviderException;
import 'package:app4training/data/languages.dart';
import 'package:app4training/widgets/loading_animation.dart';
import 'package:app4training/widgets/main_drawer.dart';
import 'package:app4training/widgets/language_selection_button.dart';

/// The standard view of this app:
/// Show a page (worksheet)
class ViewPage extends ConsumerStatefulWidget {
  final String page; // Name of the currently selected page
  final String langCode;

  const ViewPage(this.page, this.langCode, {super.key});

  @override
  ConsumerState<ViewPage> createState() => _ViewPageState();
}

class _ViewPageState extends ConsumerState<ViewPage> {
  /// Result of [checkAndLoad], kept across builds.
  ///
  /// The route builds a new ViewPage whenever its dependencies change (e.g.
  /// the theme on a dark mode switch, also while the page is hidden under
  /// another screen). Starting a new load on each of these builds flashed the
  /// loading spinner and rebuilt the whole flutter_html tree from scratch.
  Future<String>? _content;

  String get page => widget.page;
  String get langCode => widget.langCode;

  /// First check whether the background process did something since
  /// the last time we checked.
  /// Then load the pageContent
  Future<String> checkAndLoad(BuildContext context, WidgetRef ref) {
    return PerfLogger.span('page.checkAndLoad', () async {
      // Get l10n now as we can't access context after async gap later
      AppLocalizations l10n = context.l10n;
      final foundActivity =
          await ref.read(backgroundResultProvider.notifier).checkForActivity();
      if (kDebugMode) debugPrint("backgroundActivity: $foundActivity");
      if (foundActivity) {
        ref
            .watch(scaffoldMessengerProvider)
            .showSnackBar(SnackBar(content: Text(l10n.foundBgActivity)));
      }
      // build() listens to this provider, which also keeps it alive
      return ref.read(
        pageContentProvider((name: page, langCode: langCode)).future,
      );
    });
  }

  /// A picture of this page's language by its file name, from the files
  /// folder of the language (null if the language doesn't have it). Loaded
  /// by Flutter's image cache, so each file is read and decoded once.
  ImageProvider? _picture(String name) {
    final Language lang = ref.read(languageProvider(langCode));
    if (!lang.images.containsKey(name)) return null;
    return FileImage(
      ref.read(fileSystemProvider).file(join(lang.path, 'files', name)),
    );
  }

  @override
  Widget build(BuildContext context) {
    // ...but load again when a finished result (content or error) changes,
    // e.g. the language got updated or downloaded while the page is open.
    // Not on the first load: that one is still loading.
    ref.listen(pageContentProvider((name: page, langCode: langCode)), (
      previous,
      next,
    ) {
      if ((previous != null) && !previous.isLoading) {
        setState(() => _content = null);
      }
    });
    return Scaffold(
      appBar: AppBar(
        title: const Text(Globals.appTitle),
        actions: const [ShareButton(), LanguageSelectionButton()],
      ),
      drawer: MainDrawer(page, langCode),
      body: FutureBuilder(
        future: _content ??= checkAndLoad(context, ref),
        builder: (BuildContext context, AsyncSnapshot<dynamic> snapshot) {
          if (kDebugMode) debugPrint(snapshot.connectionState.toString());

          switch (snapshot.connectionState) {
            case ConnectionState.none:
            case ConnectionState.waiting:
            case ConnectionState.active:
              return loadingAnimation(context.l10n.loadingContent);
            case ConnectionState.done:
              if (kDebugMode) {
                debugPrint(
                  'Done, hasData: ${snapshot.hasData},'
                  ' Error: ${snapshot.hasError}',
                );
              }
              if (snapshot.hasError) {
                // In Riverpod v3, provider errors are wrapped in
                // ProviderException - unwrap to get the original error
                var e = snapshot.error;
                if (e is ProviderException) {
                  e = e.exception;
                }
                if (e is App4TrainingException) {
                  if ((e is PageNotFoundException) ||
                      (e is LanguageNotDownloadedException)) {
                    return ErrorMessage(
                      context.l10n.warning,
                      '${context.l10n.cantDisplayPage(page, context.l10n.getLanguageName(langCode))}\n'
                      '${context.l10n.reason} ${e.toLocalizedString(context)}',
                      icon: Icons.warning_amber,
                      iconColor: Colors.black,
                    );
                  } else if (e is LanguageCorruptedException) {
                    return ErrorMessage(
                      context.l10n.error,
                      e.toLocalizedString(context),
                    );
                  }
                }
                // What happened?!
                return ErrorMessage(
                  context.l10n.error,
                  context.l10n.internalError(e.toString()),
                );
              } else {
                String content = snapshot.data;
                // Save the selected page to the SharedPreferences to continue here
                // in case the user closes the app
                ref.read(sharedPrefsProvider).setString('recentPage', page);
                ref.read(sharedPrefsProvider).setString('recentLang', langCode);
                return SafeArea(
                  child: HtmlView(
                    content,
                    (Globals.rtlLanguages.contains(langCode))
                        ? TextDirection.rtl
                        : TextDirection.ltr,
                    images: _picture,
                  ),
                );
              }
          }
        },
      ),
    );
  }
}
