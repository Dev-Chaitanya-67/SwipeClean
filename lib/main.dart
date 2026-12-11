import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';

const kBg = Color(0xFF0E0E10);
const kCard = Color(0xFF1B1B1F);
const kKeep = Color(0xFF4CD08A);
const kDelete = Color(0xFFFF5C6C);

void main() => runApp(const SwipeCleanApp());

class SwipeCleanApp extends StatelessWidget {
  const SwipeCleanApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'SwipeClean',
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(useMaterial3: true).copyWith(
          scaffoldBackgroundColor: kBg,
          colorScheme: const ColorScheme.dark(primary: Color(0xFF7C9CFF)),
          appBarTheme: const AppBarTheme(
              backgroundColor: kBg, elevation: 0, centerTitle: true),
        ),
        home: const HomeScreen(),
      );
}

// ---------- shared widgets ----------

class Thumb extends StatefulWidget {
  final AssetEntity asset;
  final bool full;
  final BoxFit fit;
  const Thumb(
      {super.key, required this.asset, this.full = false, this.fit = BoxFit.cover});
  @override
  State<Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<Thumb> {
  late final Future<Uint8List?> f;
  @override
  void initState() {
    super.initState();
    final a = widget.asset;
    if (widget.full) {
      final aw = a.orientatedWidth == 0 ? 1 : a.orientatedWidth;
      final ah = a.orientatedHeight == 0 ? 1 : a.orientatedHeight;
      const w = 1080;
      final h = (w * ah / aw).round().clamp(200, 2400).toInt();
      f = a.thumbnailDataWithSize(ThumbnailSize(w, h));
    } else {
      f = a.thumbnailDataWithSize(const ThumbnailSize.square(250));
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
        future: f,
        builder: (c, s) {
          if (s.data == null) return Container(color: kCard);
          return Image.memory(s.data!,
              fit: widget.fit,
              gaplessPlayback: true,
              width: double.infinity,
              height: double.infinity);
        },
      );
}

String fmtDur(Duration d) {
  final m = d.inMinutes, s = d.inSeconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

class VideoDialog extends StatefulWidget {
  final AssetEntity asset;
  const VideoDialog({super.key, required this.asset});
  @override
  State<VideoDialog> createState() => _VideoDialogState();
}

class _VideoDialogState extends State<VideoDialog> {
  VideoPlayerController? c;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final file = await widget.asset.file;
      if (file == null) throw 'no file';
      final ctl = VideoPlayerController.file(file);
      await ctl.initialize();
      ctl.setLooping(true);
      ctl.play();
      if (!mounted) {
        ctl.dispose();
        return;
      }
      setState(() => c = ctl);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  void dispose() {
    c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(12),
        child: failed
            ? const SizedBox(
                height: 160, child: Center(child: Text('Cannot play this video')))
            : c == null
                ? const SizedBox(
                    height: 160,
                    child: Center(child: CircularProgressIndicator()))
                : GestureDetector(
                    onTap: () => setState(() =>
                        c!.value.isPlaying ? c!.pause() : c!.play()),
                    child: AspectRatio(
                        aspectRatio: c!.value.aspectRatio,
                        child: VideoPlayer(c!)),
                  ),
      );
}

// ---------- home ----------

class Album {
  final AssetPathEntity path;
  final int count;
  final AssetEntity? cover;
  Album(this.path, this.count, this.cover);
}

enum _S { loading, denied, ready }

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeState();
}

class _HomeState extends State<HomeScreen> with WidgetsBindingObserver {
  _S state = _S.loading;
  List<Album> albums = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed && state == _S.denied) _init();
  }

  Future<void> _init() async {
    setState(() => state = _S.loading);
    try {
      final ps = await PhotoManager.requestPermissionExtend();
      if (!ps.hasAccess) {
        if (mounted) setState(() => state = _S.denied);
        return;
      }
      await _load();
    } catch (_) {
      if (mounted) setState(() => state = _S.denied);
    }
  }

  Future<void> _load() async {
    final paths = await PhotoManager.getAssetPathList(type: RequestType.common);
    final list = await Future.wait<Album?>(paths.map((p) async {
      final c = await p.assetCountAsync;
      if (c == 0) return null;
      final first = await p.getAssetListRange(start: 0, end: 1);
      return Album(p, c, first.isEmpty ? null : first.first);
    }));
    if (!mounted) return;
    setState(() {
      albums = list.whereType<Album>().toList();
      state = _S.ready;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: const Text('SwipeClean',
              style: TextStyle(fontWeight: FontWeight.w700))),
      body: switch (state) {
        _S.loading => const Center(child: CircularProgressIndicator()),
        _S.denied => _denied(),
        _S.ready => albums.isEmpty
            ? const Center(child: Text('No photos or videos found'))
            : RefreshIndicator(
                onRefresh: _load,
                child: GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: 0.9),
                  itemCount: albums.length,
                  itemBuilder: (c, i) => _tile(albums[i]),
                ),
              ),
      },
    );
  }

  Widget _tile(Album a) => GestureDetector(
        onTap: () async {
          await Navigator.push(context,
              MaterialPageRoute(builder: (_) => GalleryScreen(album: a)));
          _load();
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Container(
            color: kCard,
            child: Column(children: [
              Expanded(
                  child: SizedBox.expand(
                      child: a.cover == null
                          ? const Icon(Icons.photo_library_outlined, size: 40)
                          : Thumb(asset: a.cover!))),
              Padding(
                padding: const EdgeInsets.all(10),
                child: Row(children: [
                  Expanded(
                      child: Text(a.path.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600))),
                  Text('${a.count}',
                      style: const TextStyle(color: Colors.white60)),
                ]),
              ),
            ]),
          ),
        ),
      );

  Widget _denied() => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.lock_outline, size: 56),
            const SizedBox(height: 16),
            const Text('Photo access needed',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            const Text(
              'SwipeClean needs access to your photos and videos so you can '
              'review them. Everything stays on your device — nothing is '
              'uploaded, and nothing is deleted without your confirmation.\n\n'
              'If you chose "Select photos" on Android 14+, only those items '
              'will appear. Choose "Allow all" for the full gallery.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70, height: 1.4),
            ),
            const SizedBox(height: 24),
            FilledButton(onPressed: _init, child: const Text('Grant access')),
            TextButton(
                onPressed: PhotoManager.openSetting,
                child: const Text('Open app settings')),
          ]),
        ),
      );
}

// ---------- gallery ----------

class GalleryScreen extends StatefulWidget {
  final Album album;
  const GalleryScreen({super.key, required this.album});
  @override
  State<GalleryScreen> createState() => _GalleryState();
}

class _GalleryState extends State<GalleryScreen> {
  List<AssetEntity>? assets;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final c = await widget.album.path.assetCountAsync;
      final list =
          await widget.album.path.getAssetListRange(start: 0, end: c);
      if (mounted) setState(() => assets = list);
    } catch (_) {
      if (mounted) setState(() => assets = []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = assets;
    return Scaffold(
      appBar: AppBar(title: Text(widget.album.path.name)),
      body: a == null
          ? const Center(child: CircularProgressIndicator())
          : a.isEmpty
              ? const Center(child: Text('No media in this folder'))
              : GridView.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 4, mainAxisSpacing: 2, crossAxisSpacing: 2),
                  itemCount: a.length,
                  itemBuilder: (c, i) => GestureDetector(
                    onTap: () async {
                      await Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => SwipeScreen(assets: a, start: i)));
                      _load();
                    },
                    child: Stack(fit: StackFit.expand, children: [
                      Thumb(asset: a[i]),
                      if (a[i].type == AssetType.video)
                        Positioned(
                          right: 4,
                          bottom: 4,
                          child: Row(children: [
                            const Icon(Icons.play_arrow,
                                size: 14, color: Colors.white),
                            Text(fmtDur(a[i].videoDuration),
                                style: const TextStyle(
                                    fontSize: 11, color: Colors.white)),
                          ]),
                        ),
                    ]),
                  ),
                ),
    );
  }
}

// ---------- swipe ----------

class Decision {
  final AssetEntity asset;
  bool del;
  bool done = false; // actually deleted from device
  Decision(this.asset, this.del);
}

Future<int> deleteDecisions(List<Decision> items) async {
  final ids = items.map((d) => d.asset.id).toList();
  final deleted = await PhotoManager.editor.deleteWithIds(ids);
  for (final d in items) {
    if (deleted.contains(d.asset.id)) d.done = true;
  }
  return deleted.length;
}

class SwipeScreen extends StatefulWidget {
  final List<AssetEntity> assets;
  final int start;
  const SwipeScreen({super.key, required this.assets, required this.start});
  @override
  State<SwipeScreen> createState() => _SwipeState();
}

class _SwipeState extends State<SwipeScreen>
    with SingleTickerProviderStateMixin {
  late final List<AssetEntity> queue = widget.assets.sublist(widget.start);
  final List<Decision> history = [];
  int i = 0;
  double dx = 0;
  bool busy = false;
  late final AnimationController ctl = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 220));
  Animation<double>? anim;

  @override
  void initState() {
    super.initState();
    ctl.addListener(() {
      if (anim != null) setState(() => dx = anim!.value);
    });
  }

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  Future<void> _animateTo(double target) async {
    busy = true;
    anim = Tween<double>(begin: dx, end: target)
        .animate(CurvedAnimation(parent: ctl, curve: Curves.easeOut));
    ctl.reset();
    await ctl.forward();
  }

  Future<void> _commit(bool del) async {
    if (busy || i >= queue.length) return;
    HapticFeedback.lightImpact();
    final w = MediaQuery.of(context).size.width;
    await _animateTo(del ? w * 1.4 : -w * 1.4);
    if (!mounted) return;
    history.add(Decision(queue[i], del));
    i++;
    setState(() {
      dx = 0;
      busy = false;
    });
    if (i >= queue.length) _finish();
  }

  Future<void> _snap() async {
    await _animateTo(0);
    busy = false;
  }

  void _undo() {
    if (busy || history.isEmpty) return;
    if (history.last.done) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('That item was already deleted')));
      return;
    }
    history.removeLast();
    setState(() => i--);
  }

  void _finish() {
    Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => SummaryScreen(history: history, total: queue.length)));
  }

  Future<void> _review() async {
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => ReviewScreen(history: history)));
    if (mounted) setState(() {});
  }

  int get pending => history.where((d) => d.del && !d.done).length;

  Widget _card(AssetEntity a) => ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Container(
          color: kCard,
          child: Stack(fit: StackFit.expand, children: [
            Thumb(key: ValueKey(a.id), asset: a, full: true, fit: BoxFit.contain),
            if (a.type == AssetType.video)
              Center(
                child: IconButton(
                  iconSize: 72,
                  icon: const Icon(Icons.play_circle_fill,
                      color: Colors.white70),
                  onPressed: () => showDialog(
                      context: context,
                      builder: (_) => VideoDialog(asset: a)),
                ),
              ),
          ]),
        ),
      );

  Widget _label(String t, Color c, Alignment al, double o) => Align(
        alignment: al,
        child: Opacity(
          opacity: o.clamp(0.0, 1.0),
          child: Container(
            margin: const EdgeInsets.all(24),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
                border: Border.all(color: c, width: 3),
                borderRadius: BorderRadius.circular(10)),
            child: Text(t,
                style: TextStyle(
                    color: c, fontSize: 28, fontWeight: FontWeight.w800)),
          ),
        ),
      );

  Widget _btn(IconData icon, Color c, String label, VoidCallback onTap,
          {double size = 64}) =>
      Column(mainAxisSize: MainAxisSize.min, children: [
        Material(
          color: c.withOpacity(0.15),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
                width: size,
                height: size,
                child: Icon(icon, color: c, size: size * 0.5)),
          ),
        ),
        const SizedBox(height: 6),
        Text(label, style: const TextStyle(fontSize: 12, color: Colors.white70)),
      ]);

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.of(context).size.width;
    final total = queue.length;
    final p = math.min(1.0, dx.abs() / (w * 0.4));
    return Scaffold(
      appBar: AppBar(
        title: Text('${math.min(i + 1, total)}/$total'),
        actions: [
          TextButton(
              onPressed: _review, child: Text('Review ($pending)')),
          IconButton(
              tooltip: 'Finish',
              icon: const Icon(Icons.flag_outlined),
              onPressed: _finish),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          LinearProgressIndicator(value: history.length / total, minHeight: 3),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: i >= total
                  ? const SizedBox()
                  : Stack(children: [
                      if (i + 1 < total)
                        Positioned.fill(
                            child: Transform.scale(
                                scale: 0.94 + 0.06 * p,
                                child: _card(queue[i + 1]))),
                      Positioned.fill(
                        child: GestureDetector(
                          onHorizontalDragUpdate: (d) {
                            if (!busy) setState(() => dx += d.delta.dx);
                          },
                          onHorizontalDragEnd: (d) {
                            if (busy) return;
                            final v = d.primaryVelocity ?? 0;
                            if (dx > w * 0.3 || v > 900) {
                              _commit(true);
                            } else if (dx < -w * 0.3 || v < -900) {
                              _commit(false);
                            } else {
                              _snap();
                            }
                          },
                          child: Transform.translate(
                            offset: Offset(dx, 0),
                            child: Transform.rotate(
                              angle: dx / w * 0.35,
                              child: Stack(fit: StackFit.expand, children: [
                                _card(queue[i]),
                                if (dx > 10)
                                  _label('DELETE', kDelete, Alignment.topLeft,
                                      dx / 120),
                                if (dx < -10)
                                  _label('KEEP', kKeep, Alignment.topRight,
                                      -dx / 120),
                              ]),
                            ),
                          ),
                        ),
                      ),
                    ]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 16, top: 4),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              _btn(Icons.check, kKeep, 'Keep ←', () => _commit(false)),
              _btn(Icons.undo, Colors.white70, 'Undo', _undo, size: 52),
              _btn(Icons.delete_outline, kDelete, 'Delete →', () => _commit(true)),
            ]),
          ),
        ]),
      ),
    );
  }
}

// ---------- summary & review ----------

class SummaryScreen extends StatefulWidget {
  final List<Decision> history;
  final int total;
  const SummaryScreen({super.key, required this.history, required this.total});
  @override
  State<SummaryScreen> createState() => _SummaryState();
}

class _SummaryState extends State<SummaryScreen> {
  Widget _stat(String label, int v, Color c) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 20),
          decoration: BoxDecoration(
              color: kCard, borderRadius: BorderRadius.circular(16)),
          child: Column(children: [
            Text('$v',
                style: TextStyle(
                    fontSize: 34, fontWeight: FontWeight.w800, color: c)),
            const SizedBox(height: 4),
            Text(label, style: const TextStyle(color: Colors.white60)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final h = widget.history;
    final marked = h.where((d) => d.del).length;
    final kept = h.length - marked;
    final pending = h.where((d) => d.del && !d.done).length;
    final deleted = h.where((d) => d.done).length;
    return Scaffold(
      appBar: AppBar(title: const Text('Summary'), automaticallyImplyLeading: false),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(children: [
          const SizedBox(height: 12),
          Text('${h.length} of ${widget.total} reviewed',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 20),
          Row(children: [
            _stat('Kept', kept, kKeep),
            const SizedBox(width: 12),
            _stat('Marked', marked, kDelete),
          ]),
          const SizedBox(height: 12),
          if (deleted > 0)
            Text('$deleted deleted from your device',
                style: const TextStyle(color: Colors.white70)),
          const Spacer(),
          if (pending > 0) ...[
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: kDelete,
                    padding: const EdgeInsets.all(16)),
                onPressed: () async {
                  await Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => ReviewScreen(history: h)));
                  if (mounted) setState(() {});
                },
                child: Text('Review & delete ($pending)'),
              ),
            ),
            const SizedBox(height: 10),
          ],
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(padding: const EdgeInsets.all(16)),
              onPressed: () =>
                  Navigator.of(context).popUntil((r) => r.isFirst),
              child: const Text('Done'),
            ),
          ),
        ]),
      ),
    );
  }
}

class ReviewScreen extends StatefulWidget {
  final List<Decision> history;
  const ReviewScreen({super.key, required this.history});
  @override
  State<ReviewScreen> createState() => _ReviewState();
}

class _ReviewState extends State<ReviewScreen> {
  bool working = false;
  List<Decision> get items =>
      widget.history.where((d) => d.del && !d.done).toList();

  Future<void> _delete() async {
    final list = items;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Delete ${list.length} item(s)?'),
        content: const Text(
            'Android will ask you to confirm. Deleted items may be moved to '
            'your Trash/Recently deleted depending on your device.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Continue')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => working = true);
    String msg;
    try {
      final n = await deleteDecisions(list);
      msg = n == 0 ? 'Nothing was deleted' : '$n item(s) deleted';
    } catch (_) {
      msg = 'Deletion failed';
    }
    if (!mounted) return;
    setState(() => working = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final list = items;
    return Scaffold(
      appBar: AppBar(title: const Text('Marked for deletion')),
      body: Column(children: [
        const Padding(
          padding: EdgeInsets.all(8),
          child: Text('Tap an item to restore it (keep)',
              style: TextStyle(color: Colors.white60)),
        ),
        Expanded(
          child: list.isEmpty
              ? const Center(child: Text('Nothing marked'))
              : GridView.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3, mainAxisSpacing: 3, crossAxisSpacing: 3),
                  itemCount: list.length,
                  itemBuilder: (c, i) => GestureDetector(
                    onTap: () => setState(() => list[i].del = false),
                    child: Stack(fit: StackFit.expand, children: [
                      Thumb(asset: list[i].asset),
                      Container(color: kDelete.withOpacity(0.18)),
                      if (list[i].asset.type == AssetType.video)
                        const Positioned(
                            right: 4,
                            bottom: 4,
                            child: Icon(Icons.videocam, size: 16)),
                    ]),
                  ),
                ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: kDelete,
                    padding: const EdgeInsets.all(16)),
                onPressed: list.isEmpty || working ? null : _delete,
                child: working
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : Text('Delete ${list.length} item(s)'),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
