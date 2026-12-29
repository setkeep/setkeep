import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Work-build opt-in only. This is not a new default media provider.
const talkToFitPreviewEnabled =
    bool.fromEnvironment('SETKEEP_TALKTOFIT_PREVIEW');

class TalkToFitPreviewSample {
  const TalkToFitPreviewSample(this.exerciseId, this.clipId);

  final String exerciseId;
  final String clipId;

  String get assetPath => 'assets/talktofit_preview/$exerciseId.html';
}

class TalkToFitPreviewCatalog {
  static const samples = [
    TalkToFitPreviewSample('bench_press', 'barbell-bench-press'),
    TalkToFitPreviewSample('wall_sit', 'wall-sit'),
    TalkToFitPreviewSample(
      'plate_loaded_bench_press',
      'lever-lying-chest-press-plate-loaded',
    ),
  ];

  /// Exact stable SETKEEP IDs only, no name/alias/fallback inference.
  static TalkToFitPreviewSample? forExerciseId(String? exerciseId) {
    for (final sample in samples) {
      if (sample.exerciseId == exerciseId) return sample;
    }
    return null;
  }
}

bool get _supportedPlatform =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

Future<bool> _assetAvailable(TalkToFitPreviewSample sample) async {
  try {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    return manifest.listAssets().contains(sample.assetPath);
  } catch (_) {
    return false;
  }
}

/// Leaves the existing video (or muscle guide) visible; opening the 3D preview
/// is an explicit separate route so old media playback pauses as usual.
class TalkToFitPreviewButton extends StatefulWidget {
  const TalkToFitPreviewButton({
    super.key,
    required this.exerciseId,
    required this.exerciseTitle,
    this.enabled = talkToFitPreviewEnabled,
    this.assetAvailable = _assetAvailable,
  });

  final String? exerciseId;
  final String exerciseTitle;
  final bool enabled;
  final Future<bool> Function(TalkToFitPreviewSample) assetAvailable;

  @override
  State<TalkToFitPreviewButton> createState() =>
      _TalkToFitPreviewButtonState();
}

class _TalkToFitPreviewButtonState extends State<TalkToFitPreviewButton> {
  Future<bool>? _available;

  TalkToFitPreviewSample? get _sample =>
      TalkToFitPreviewCatalog.forExerciseId(widget.exerciseId);

  @override
  void initState() {
    super.initState();
    _checkAsset();
  }

  @override
  void didUpdateWidget(covariant TalkToFitPreviewButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.exerciseId != widget.exerciseId ||
        oldWidget.enabled != widget.enabled ||
        oldWidget.assetAvailable != widget.assetAvailable) {
      _checkAsset();
    }
  }

  void _checkAsset() {
    final sample = _sample;
    _available = widget.enabled && _supportedPlatform && sample != null
        ? widget.assetAvailable(sample)
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final sample = _sample;
    if (sample == null || _available == null) {
      return const SizedBox.shrink();
    }
    return FutureBuilder<bool>(
      future: _available,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done ||
            snapshot.data != true) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: OutlinedButton.icon(
            key: const Key('talkToFitPreviewButton'),
            icon: const Icon(Icons.view_in_ar_rounded),
            label: const Text('3Dフォーム（試用）'),
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => TalkToFitPreviewPage(
                  sample: sample,
                  exerciseTitle: widget.exerciseTitle,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class TalkToFitPreviewPage extends StatefulWidget {
  const TalkToFitPreviewPage({
    super.key,
    required this.sample,
    required this.exerciseTitle,
  });

  final TalkToFitPreviewSample sample;
  final String exerciseTitle;

  @override
  State<TalkToFitPreviewPage> createState() =>
      _TalkToFitPreviewPageState();
}

class _TalkToFitPreviewPageState extends State<TalkToFitPreviewPage>
    with WidgetsBindingObserver {
  WebViewController? _controller;
  Timer? _timeout;
  bool _ready = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_open());
  }

  void _fail() {
    _timeout?.cancel();
    if (!mounted) return;
    setState(() {
      _ready = false;
      _failed = true;
      _controller = null;
    });
  }

  Future<void> _open() async {
    if (!_supportedPlatform ||
        !TalkToFitPreviewCatalog.samples.contains(widget.sample)) {
      _fail();
      return;
    }
    try {
      if (!await _assetAvailable(widget.sample)) {
        _fail();
        return;
      }
      if (!mounted) return;
      final controller = WebViewController();
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            final allowed = uri != null && uri.scheme == 'file' &&
                uri.path.endsWith('/${widget.sample.assetPath}');
            // The initial blank document and this exact bundled file only.
            return request.url == 'about:blank' || allowed
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame != false) _fail();
          },
        ),
      );
      await controller.addJavaScriptChannel(
        'SetkeepTalktoFit',
        onMessageReceived: (message) {
          if (!mounted || _failed) return;
          if (message.message == 'ready') {
            _timeout?.cancel();
            setState(() => _ready = true);
          } else if (message.message == 'error') {
            _fail();
          }
        },
      );
      if (!mounted) return;
      setState(() => _controller = controller);
      _timeout = Timer(const Duration(seconds: 20), _fail);
      await controller.loadFlutterAsset(widget.sample.assetPath);
    } catch (_) {
      _fail();
    }
  }

  Future<void> _javascript(String source) async {
    try {
      await _controller?.runJavaScript(source);
    } catch (_) {
      // Closing or backgrounding the local preview must not disturb workout
      // recording or navigation.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      unawaited(_javascript('window.__setkeepPause && window.__setkeepPause()'));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timeout?.cancel();
    unawaited(
      _javascript('window.__setkeepDispose && window.__setkeepDispose()'),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      appBar: AppBar(title: Text(widget.exerciseTitle)),
      body: SafeArea(
        child: _failed
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('3Dフォームを再生できませんでした。'),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('元のフォームに戻る'),
                      ),
                    ],
                  ),
                ),
              )
            : Stack(
                children: [
                  if (controller != null)
                    Positioned.fill(child: WebViewWidget(controller: controller)),
                  if (!_ready)
                    const Center(child: CircularProgressIndicator()),
                ],
              ),
      ),
    );
  }
}
