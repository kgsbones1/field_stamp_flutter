import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:gal/gal.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

const String kElipsisLogoAsset = 'assets/images/elipsis_logo.jpg';

enum GpsFormat {
  decimalDegrees('Decimal Degrees (DD)'),
  degreesMinutesSeconds('Degrees Minutes Seconds (DMS)');

  final String label;
  const GpsFormat(this.label);

  static GpsFormat fromName(String? value) {
    return GpsFormat.values.firstWhere(
      (e) => e.name == value,
      orElse: () => GpsFormat.decimalDegrees,
    );
  }
}

enum StampPosition {
  bottomLeft('Bottom Left'),
  bottomRight('Bottom Right'),
  topLeft('Top Left');

  final String label;
  const StampPosition(this.label);

  static StampPosition fromName(String? value) {
    return StampPosition.values.firstWhere(
      (e) => e.name == value,
      orElse: () => StampPosition.bottomLeft,
    );
  }
}

enum VideoQualityOption {
  hd720p('HD (720p)', ResolutionPreset.medium),
  fullHd1080p('Full HD (1080p)', ResolutionPreset.high);

  final String label;
  final ResolutionPreset preset;
  const VideoQualityOption(this.label, this.preset);

  static VideoQualityOption fromName(String? value) {
    return VideoQualityOption.values.firstWhere(
      (e) => e.name == value,
      orElse: () => VideoQualityOption.hd720p,
    );
  }
}

class StampSettings {
  final bool showCompass;
  final bool showAddress;
  final bool use24HourTime;
  final GpsFormat gpsFormat;
  final StampPosition stampPosition;
  final VideoQualityOption videoQuality;
  final int logoOpacityPercent;
  final int boxOpacityPercent;

  const StampSettings({
    this.showCompass = true,
    this.showAddress = true,
    this.use24HourTime = false,
    this.gpsFormat = GpsFormat.decimalDegrees,
    this.stampPosition = StampPosition.bottomLeft,
    this.videoQuality = VideoQualityOption.hd720p,
    this.logoOpacityPercent = 85,
    this.boxOpacityPercent = 65,
  });

  double get logoOpacity => logoOpacityPercent.clamp(0, 100) / 100.0;
  double get boxOpacity => boxOpacityPercent.clamp(0, 100) / 100.0;

  StampSettings copyWith({
    bool? showCompass,
    bool? showAddress,
    bool? use24HourTime,
    GpsFormat? gpsFormat,
    StampPosition? stampPosition,
    VideoQualityOption? videoQuality,
    int? logoOpacityPercent,
    int? boxOpacityPercent,
  }) {
    return StampSettings(
      showCompass: showCompass ?? this.showCompass,
      showAddress: showAddress ?? this.showAddress,
      use24HourTime: use24HourTime ?? this.use24HourTime,
      gpsFormat: gpsFormat ?? this.gpsFormat,
      stampPosition: stampPosition ?? this.stampPosition,
      videoQuality: videoQuality ?? this.videoQuality,
      logoOpacityPercent: logoOpacityPercent ?? this.logoOpacityPercent,
      boxOpacityPercent: boxOpacityPercent ?? this.boxOpacityPercent,
    );
  }
}

class SettingsStore {
  static const String _keyShowCompass = 'show_compass';
  static const String _keyShowAddress = 'show_address';
  static const String _key24Hour = 'use_24_hour';
  static const String _keyGpsFormat = 'gps_format';
  static const String _keyStampPosition = 'stamp_position';
  static const String _keyVideoQuality = 'video_quality';
  static const String _keyLogoOpacity = 'logo_opacity';
  static const String _keyBoxOpacity = 'box_opacity';

  static Future<StampSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    return StampSettings(
      showCompass: prefs.getBool(_keyShowCompass) ?? true,
      showAddress: prefs.getBool(_keyShowAddress) ?? true,
      use24HourTime: prefs.getBool(_key24Hour) ?? false,
      gpsFormat: GpsFormat.fromName(prefs.getString(_keyGpsFormat)),
      stampPosition: StampPosition.fromName(prefs.getString(_keyStampPosition)),
      videoQuality: VideoQualityOption.fromName(
        prefs.getString(_keyVideoQuality),
      ),
      logoOpacityPercent: prefs.getInt(_keyLogoOpacity) ?? 85,
      boxOpacityPercent: prefs.getInt(_keyBoxOpacity) ?? 65,
    );
  }

  static Future<void> save(StampSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyShowCompass, settings.showCompass);
    await prefs.setBool(_keyShowAddress, settings.showAddress);
    await prefs.setBool(_key24Hour, settings.use24HourTime);
    await prefs.setString(_keyGpsFormat, settings.gpsFormat.name);
    await prefs.setString(_keyStampPosition, settings.stampPosition.name);
    await prefs.setString(_keyVideoQuality, settings.videoQuality.name);
    await prefs.setInt(_keyLogoOpacity, settings.logoOpacityPercent);
    await prefs.setInt(_keyBoxOpacity, settings.boxOpacityPercent);
  }
}

enum MarkupTool { none, pen, circle, arrow, text }

enum MarkupFontStyle {
  sans('Sans', null),
  serif('Serif', 'serif'),
  mono('Mono', 'monospace');

  final String label;
  final String? fontFamily;
  const MarkupFontStyle(this.label, this.fontFamily);
}

enum MarkupThickness {
  normal('Normal', FontWeight.w500),
  bold('Bold', FontWeight.w700),
  heavy('Heavy', FontWeight.w900);

  final String label;
  final FontWeight fontWeight;
  const MarkupThickness(this.label, this.fontWeight);
}

class MarkupStroke {
  final MarkupTool tool;
  final Color color;
  final List<Offset> points;
  final String text;
  final double fontSize;
  final MarkupFontStyle fontStyle;
  final MarkupThickness thickness;

  const MarkupStroke({
    required this.tool,
    required this.color,
    required this.points,
    this.text = '',
    this.fontSize = 22,
    this.fontStyle = MarkupFontStyle.sans,
    this.thickness = MarkupThickness.bold,
  });

  MarkupStroke copyWith({
    Color? color,
    List<Offset>? points,
    String? text,
    double? fontSize,
    MarkupFontStyle? fontStyle,
    MarkupThickness? thickness,
  }) {
    return MarkupStroke(
      tool: tool,
      color: color ?? this.color,
      points: points ?? this.points,
      text: text ?? this.text,
      fontSize: fontSize ?? this.fontSize,
      fontStyle: fontStyle ?? this.fontStyle,
      thickness: thickness ?? this.thickness,
    );
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FieldStampApp());
}

class FieldStampApp extends StatelessWidget {
  const FieldStampApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FieldStamp',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1565C0),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const FieldStampCameraScreen(),
    );
  }
}

class FieldStampCameraScreen extends StatefulWidget {
  const FieldStampCameraScreen({super.key});

  @override
  State<FieldStampCameraScreen> createState() => _FieldStampCameraScreenState();
}

class _FieldStampCameraScreenState extends State<FieldStampCameraScreen>
    with WidgetsBindingObserver {
  final GlobalKey _stampBoundaryKey = GlobalKey();
  final TextEditingController _noteController = TextEditingController();
  final List<File> _capturedPhotos = [];

  StampSettings _settings = const StampSettings();
  CameraController? _cameraController;
  List<CameraDescription> _cameras = const [];
  bool _isInitializing = true;
  String? _errorMessage;

  bool _flashOn = false;
  double _minZoom = 1.0;
  double _maxZoom = 1.0;
  double _currentZoom = 1.0;

  bool _isRecordingVideo = false;
  bool _isBusy = false;

  Position? _position;
  String _addressText = 'Locating address...';
  DateTime _now = DateTime.now();
  Timer? _clockTimer;
  Timer? _locationTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() => _now = DateTime.now());
      }
    });
    _initAll();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clockTimer?.cancel();
    _locationTimer?.cancel();
    WakelockPlus.disable();
    _cameraController?.dispose();
    _noteController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _cameraController;
    if (state == AppLifecycleState.inactive) {
      controller?.dispose();
    } else if (state == AppLifecycleState.resumed) {
      _initCamera();
      _refreshLocationOnly();
    }
  }

  Future<void> _initAll() async {
    final loaded = await SettingsStore.load();
    if (mounted) {
      setState(() => _settings = loaded);
    }
    await _loadExistingPreviewFiles();
    await _initCamera();
    await _initLocation();
    _locationTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      _refreshLocationOnly();
    });
  }

  Future<Directory> _previewCacheDir() async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${appDir.path}/stamped_previews');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> _loadExistingPreviewFiles() async {
    final dir = await _previewCacheDir();
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.toLowerCase().endsWith('.png'))
        .toList()
      ..sort((a, b) => b.path.compareTo(a.path));
    if (mounted) {
      setState(() {
        _capturedPhotos
          ..clear()
          ..addAll(files);
      });
    }
  }

  Future<void> _saveToDeviceCameraRoll(
    String filePath, {
    bool isVideo = false,
  }) async {
    if (isVideo) {
      await Gal.putVideo(filePath, album: 'Camera');
    } else {
      await Gal.putImage(filePath, album: 'Camera');
    }
  }

  Future<void> _openPreviewGallery({int initialIndex = 0}) async {
    if (_capturedPhotos.isEmpty) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PhotoPreviewGalleryScreen(
          photos: _capturedPhotos,
          initialIndex: initialIndex,
          onDeletePhoto: (File file) async {
            if (await file.exists()) {
              await file.delete();
            }
            if (mounted) {
              setState(() {
                _capturedPhotos.removeWhere((f) => f.path == file.path);
              });
            }
          },
          onSaveMarkedUpPhoto: (File markedFile) async {
            await _saveToDeviceCameraRoll(markedFile.path);
            if (mounted) {
              setState(() {
                _capturedPhotos.insert(0, markedFile);
              });
            }
          },
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openSettings() async {
    final previousQuality = _settings.videoQuality;
    final updated = await Navigator.of(context).push<StampSettings>(
      MaterialPageRoute(
        builder: (_) => StampSettingsScreen(initialSettings: _settings),
      ),
    );
    if (updated == null || !mounted) return;
    await SettingsStore.save(updated);
    setState(() => _settings = updated);
    if (updated.videoQuality != previousQuality && !_isRecordingVideo) {
      await _initCamera();
    }
  }

  Future<void> _initLocation() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted) setState(() => _addressText = 'Location services off');
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied) {
        if (mounted) setState(() => _addressText = 'Location permission denied');
        return;
      }
      if (permission == LocationPermission.deniedForever) {
        if (mounted) {
          setState(() => _addressText = 'Enable location in App Settings');
        }
        return;
      }

      await _refreshLocationOnly();
    } catch (e) {
      if (mounted) {
        setState(() => _addressText = 'Location error: $e');
      }
    }
  }

  Future<void> _refreshLocationOnly() async {
    try {
      final lastKnown = await Geolocator.getLastKnownPosition();
      if (lastKnown != null && _position == null && mounted) {
        setState(() => _position = lastKnown);
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8),
        ),
      );
      if (!mounted) return;
      setState(() => _position = pos);
      await _updateAddressFromPosition(pos);
    } catch (_) {
      final fallback = _position ?? await Geolocator.getLastKnownPosition();
      if (fallback != null && mounted) {
        setState(() => _position = fallback);
        await _updateAddressFromPosition(fallback);
      } else if (mounted && _position == null) {
        setState(() => _addressText = 'Waiting for GPS signal...');
      }
    }
  }

  Future<void> _updateAddressFromPosition(Position pos) async {
    try {
      final placemarks = await placemarkFromCoordinates(
        pos.latitude,
        pos.longitude,
      );
      if (!mounted || placemarks.isEmpty) return;

      final p = placemarks.first;
      final parts = <String>[
        if ((p.street ?? '').trim().isNotEmpty) p.street!.trim(),
        if ((p.locality ?? '').trim().isNotEmpty) p.locality!.trim(),
        if ((p.administrativeArea ?? '').trim().isNotEmpty)
          p.administrativeArea!.trim(),
      ];
      if (mounted) {
        setState(() {
          _addressText =
              parts.isEmpty ? 'Address unavailable' : parts.join(', ');
        });
      }
    } catch (_) {
      if (mounted && _addressText == 'Locating address...') {
        setState(() => _addressText = 'Address unavailable');
      }
    }
  }

  Future<void> _initCamera() async {
    setState(() {
      _isInitializing = true;
      _errorMessage = null;
    });
    try {
      await _cameraController?.dispose();
      _cameras = await availableCameras();
      if (_cameras.isEmpty) {
        setState(() {
          _isInitializing = false;
          _errorMessage = 'No camera detected on this device.';
        });
        return;
      }

      final rear = _cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => _cameras.first,
      );

      final controller = CameraController(
        rear,
        _settings.videoQuality.preset,
        enableAudio: true,
      );
      await controller.initialize();
      await controller.setFlashMode(
        _flashOn ? FlashMode.torch : FlashMode.off,
      );

      final minZ = await controller.getMinZoomLevel();
      final maxZ = await controller.getMaxZoomLevel();

      if (!mounted) {
        await controller.dispose();
        return;
      }

      setState(() {
        _cameraController = controller;
        _minZoom = minZ;
        _maxZoom = maxZ.clamp(minZ, 8.0);
        _currentZoom = _currentZoom.clamp(_minZoom, _maxZoom);
        _isInitializing = false;
      });
    } on CameraException catch (e) {
      if (!mounted) return;
      setState(() {
        _isInitializing = false;
        _errorMessage = e.description ?? 'Camera failed to initialize.';
      });
    }
  }

  Future<void> _toggleFlash() async {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;
    final next = !_flashOn;
    await controller.setFlashMode(next ? FlashMode.torch : FlashMode.off);
    if (mounted) setState(() => _flashOn = next);
  }

  Future<void> _setZoom(double zoom) async {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;
    final clamped = zoom.clamp(_minZoom, _maxZoom);
    await controller.setZoomLevel(clamped);
    if (mounted) setState(() => _currentZoom = clamped);
  }

  Future<void> _captureStampedPhoto() async {
    final controller = _cameraController;
    if (controller == null ||
        !controller.value.isInitialized ||
        _isBusy ||
        _isRecordingVideo) {
      return;
    }

    setState(() => _isBusy = true);
    XFile? rawFile;
    try {
      rawFile = await controller.takePicture();
      await Future<void>.delayed(const Duration(milliseconds: 60));

      final boundary =
          _stampBoundaryKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) {
        throw Exception('Stamp surface not ready');
      }

      final ui.Image image = await boundary.toImage(pixelRatio: 2.0);
      final ByteData? byteData = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      image.dispose();

      if (byteData == null) {
        throw Exception('Could not encode stamped image');
      }

      final previewDir = await _previewCacheDir();
      final stampedPath =
          '${previewDir.path}/FieldStamp_${DateTime.now().millisecondsSinceEpoch}.png';
      final stampedFile = File(stampedPath);
      await stampedFile.writeAsBytes(byteData.buffer.asUint8List());

      await _saveToDeviceCameraRoll(stampedPath);

      if (mounted) {
        setState(() {
          _capturedPhotos.insert(0, stampedFile);
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Saved 1 stamped photo to Camera roll'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Capture error: $e')),
        );
      }
    } finally {
      if (rawFile != null) {
        final raw = File(rawFile.path);
        if (await raw.exists()) {
          await raw.delete();
        }
      }
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _toggleVideoRecording() async {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized || _isBusy) {
      return;
    }

    setState(() => _isBusy = true);
    try {
      if (!_isRecordingVideo) {
        await controller.startVideoRecording();
        await WakelockPlus.enable();
        if (mounted) setState(() => _isRecordingVideo = true);
      } else {
        if (!controller.value.isRecordingVideo) {
          await WakelockPlus.disable();
          if (mounted) setState(() => _isRecordingVideo = false);
          return;
        }
        final XFile video = await controller.stopVideoRecording();
        await WakelockPlus.disable();
        if (mounted) setState(() => _isRecordingVideo = false);

        final savedPath = video.path;
        await _saveToDeviceCameraRoll(savedPath, isVideo: true);
        final tempVideo = File(savedPath);
        if (await tempVideo.exists()) {
          await tempVideo.delete();
        }

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Saved video to Camera roll'),
              duration: Duration(seconds: 2),
            ),
          );
        }
      }
    } catch (e) {
      await WakelockPlus.disable();
      if (mounted) {
        setState(() => _isRecordingVideo = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Video error: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  String _formatTimestamp(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    final datePart = '${two(dt.month)}/${two(dt.day)}/${dt.year}';
    if (_settings.use24HourTime) {
      return '$datePart  ${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
    }
    final period = dt.hour >= 12 ? 'PM' : 'AM';
    final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    return '$datePart  $hour12:${two(dt.minute)}:${two(dt.second)} $period';
  }

  String _toDms(double deg, bool isLat) {
    final hemi = isLat ? (deg >= 0 ? 'N' : 'S') : (deg >= 0 ? 'E' : 'W');
    final absVal = deg.abs();
    final d = absVal.floor();
    final minFloat = (absVal - d) * 60.0;
    final m = minFloat.floor();
    final s = (minFloat - m) * 60.0;
    return '$d°${m.toString().padLeft(2, '0')}\'${s.toStringAsFixed(1)}"$hemi';
  }

  String _formatGps(Position? pos) {
    if (pos == null) return 'GPS: Acquiring...';
    if (_settings.gpsFormat == GpsFormat.degreesMinutesSeconds) {
      return 'GPS: ${_toDms(pos.latitude, true)}, ${_toDms(pos.longitude, false)}';
    }
    return 'GPS: ${pos.latitude.toStringAsFixed(6)}, '
        '${pos.longitude.toStringAsFixed(6)}';
  }

  String _formatHeading(Position? pos) {
    if (pos == null ||
        pos.heading < 0 ||
        (pos.headingAccuracy <= 0 && pos.heading == 0.0)) {
      return 'HDG: --°';
    }
    const dirs = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
    final idx = (((pos.heading % 360) + 22.5) ~/ 45) % 8;
    return 'HDG: ${dirs[idx]} ${pos.heading.round()}°';
  }

  Positioned _buildStampPositioned(Widget child) {
    switch (_settings.stampPosition) {
      case StampPosition.bottomRight:
        return Positioned(right: 10, bottom: 10, child: child);
      case StampPosition.topLeft:
        return Positioned(left: 10, top: 10, child: child);
      case StampPosition.bottomLeft:
        return Positioned(left: 10, bottom: 10, child: child);
    }
  }

  Widget _buildViewfinderWithStamp(CameraController? controller) {
    final noteText = _noteController.text.trim();
    return RepaintBoundary(
      key: _stampBoundaryKey,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_isInitializing)
            const Center(child: CircularProgressIndicator())
          else if (_errorMessage != null ||
              controller == null ||
              !controller.value.isInitialized)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _errorMessage ?? 'Camera unavailable',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          else
            CameraPreview(controller),
          _buildStampPositioned(
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(
                    alpha: _settings.boxOpacity,
                  ),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.white24),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Opacity(
                      opacity: _settings.logoOpacity,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: Image.asset(
                          kElipsisLogoAsset,
                          width: 48,
                          height: 48,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _formatTimestamp(_now),
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                          Text(
                            _formatGps(_position),
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.white,
                            ),
                          ),
                          if (_settings.showCompass)
                            Text(
                              _formatHeading(_position),
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.white70,
                              ),
                            ),
                          if (_settings.showAddress)
                            Text(
                              _addressText,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.white70,
                              ),
                            ),
                          if (noteText.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              noteText,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: Colors.lightBlueAccent,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildZoomSlider() {
    if (_maxZoom <= _minZoom) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Text(
            '${_currentZoom.toStringAsFixed(1)}x',
            style: const TextStyle(fontSize: 12),
          ),
          Expanded(
            child: Slider(
              value: _currentZoom,
              min: _minZoom,
              max: _maxZoom,
              onChanged: _setZoom,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNoteField() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: TextField(
        controller: _noteController,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          hintText: 'Optional note (blank by default)',
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 8,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
          ),
          suffixIcon: _noteController.text.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.clear, size: 18),
                  onPressed: () {
                    _noteController.clear();
                    setState(() {});
                  },
                ),
        ),
      ),
    );
  }

  Widget _buildCaptureRow({bool compact = false}) {
    final hPad = compact ? 10.0 : 18.0;
    final vPad = compact ? 10.0 : 14.0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          GestureDetector(
            onTap: _capturedPhotos.isEmpty
                ? null
                : () => _openPreviewGallery(initialIndex: 0),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: Colors.white12,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.white38),
                  ),
                  child: _capturedPhotos.isEmpty
                      ? const Icon(
                          Icons.photo_library_outlined,
                          color: Colors.white54,
                        )
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(7),
                          child: Image.file(
                            _capturedPhotos.first,
                            fit: BoxFit.cover,
                          ),
                        ),
                ),
                if (_capturedPhotos.isNotEmpty)
                  Positioned(
                    right: -6,
                    top: -6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.blue,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${_capturedPhotos.length}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          ElevatedButton.icon(
            onPressed: _isRecordingVideo ? null : _captureStampedPhoto,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.blue,
              foregroundColor: Colors.white,
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
            ),
            icon: const Icon(Icons.camera_alt, size: 18),
            label: const Text('Photo'),
          ),
          ElevatedButton.icon(
            onPressed: _toggleVideoRecording,
            style: ElevatedButton.styleFrom(
              backgroundColor: _isRecordingVideo ? Colors.green : Colors.red,
              foregroundColor: Colors.white,
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
            ),
            icon: Icon(
              _isRecordingVideo ? Icons.stop : Icons.videocam,
              size: 18,
            ),
            label: Text(_isRecordingVideo ? 'Recording' : 'Video'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = _cameraController;
    final isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'FieldStamp',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.4,
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        onPressed: _toggleFlash,
                        icon: Icon(
                          _flashOn ? Icons.flash_on : Icons.flash_off,
                          color: _flashOn ? Colors.amber : Colors.white,
                        ),
                        tooltip: 'Toggle Flashlight',
                      ),
                      IconButton(
                        onPressed: _isRecordingVideo ? null : _openSettings,
                        icon: const Icon(Icons.settings, color: Colors.white),
                        tooltip: 'Stamp Settings',
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: isLandscape
                  ? Row(
                      children: [
                        Expanded(
                          flex: 7,
                          child: _buildViewfinderWithStamp(controller),
                        ),
                        SizedBox(
                          width: 280,
                          child: SingleChildScrollView(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                _buildZoomSlider(),
                                _buildNoteField(),
                                _buildCaptureRow(compact: true),
                              ],
                            ),
                          ),
                        ),
                      ],
                    )
                  : Column(
                      children: [
                        Expanded(child: _buildViewfinderWithStamp(controller)),
                        _buildZoomSlider(),
                        _buildNoteField(),
                        _buildCaptureRow(),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class PhotoPreviewGalleryScreen extends StatefulWidget {
  final List<File> photos;
  final int initialIndex;
  final Future<void> Function(File file) onDeletePhoto;
  final Future<void> Function(File markedFile) onSaveMarkedUpPhoto;

  const PhotoPreviewGalleryScreen({
    super.key,
    required this.photos,
    required this.initialIndex,
    required this.onDeletePhoto,
    required this.onSaveMarkedUpPhoto,
  });

  @override
  State<PhotoPreviewGalleryScreen> createState() =>
      _PhotoPreviewGalleryScreenState();
}

class _PhotoPreviewGalleryScreenState extends State<PhotoPreviewGalleryScreen> {
  static const List<Color> _palette = [
    Colors.red,
    Colors.amber,
    Colors.blue,
    Colors.green,
    Colors.white,
  ];

  final GlobalKey _canvasBoundaryKey = GlobalKey();
  late PageController _pageController;
  late List<File> _items;
  late int _currentIndex;

  MarkupTool _activeTool = MarkupTool.none;
  Color _activeColor = Colors.red;
  double _textSize = 24.0;
  MarkupFontStyle _activeFont = MarkupFontStyle.sans;
  MarkupThickness _activeThickness = MarkupThickness.bold;
  final List<MarkupStroke> _strokes = [];
  int? _selectedTextIndex;
  MarkupStroke? _draftStroke;
  bool _isSavingMarkup = false;

  @override
  void initState() {
    super.initState();
    _items = List<File>.from(widget.photos);
    _currentIndex = widget.initialIndex.clamp(
      0,
      _items.isEmpty ? 0 : _items.length - 1,
    );
    _pageController = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _clearMarkupState() {
    _strokes.clear();
    _draftStroke = null;
    _selectedTextIndex = null;
    _activeTool = MarkupTool.none;
  }

  MarkupStroke? get _selectedTextStroke {
    final idx = _selectedTextIndex;
    if (idx == null || idx < 0 || idx >= _strokes.length) return null;
    if (_strokes[idx].tool != MarkupTool.text) return null;
    return _strokes[idx];
  }

  Future<void> _shareCurrent() async {
    if (_items.isEmpty) return;
    final currentFile = _items[_currentIndex];
    await SharePlus.instance.share(
      ShareParams(files: [XFile(currentFile.path)]),
    );
  }

  Future<void> _deleteCurrent() async {
    if (_items.isEmpty) return;
    final target = _items[_currentIndex];
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Photo?'),
        content: const Text('Remove this photo from FieldStamp previews?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await widget.onDeletePhoto(target);
    if (!mounted) return;
    setState(() {
      _clearMarkupState();
      _items.removeAt(_currentIndex);
      if (_items.isEmpty) {
        Navigator.of(context).pop();
        return;
      }
      if (_currentIndex >= _items.length) {
        _currentIndex = _items.length - 1;
      }
    });
  }

  Future<String?> _showTextInputDialog({
    required String title,
    String initialText = '',
  }) async {
    String draftText = initialText;
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextFormField(
          initialValue: initialText,
          autofocus: true,
          onChanged: (value) => draftText = value,
          onFieldSubmitted: (value) => Navigator.of(ctx).pop(value.trim()),
          decoration: const InputDecoration(hintText: 'Enter note or label'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(draftText.trim()),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
  }

  Future<void> _promptTextAt(Offset point) async {
    final entered = await _showTextInputDialog(title: 'Add Markup Text');
    if (entered == null || entered.isEmpty || !mounted) return;
    setState(() {
      _strokes.add(
        MarkupStroke(
          tool: MarkupTool.text,
          color: _activeColor,
          points: [point],
          text: entered,
          fontSize: _textSize,
          fontStyle: _activeFont,
          thickness: _activeThickness,
        ),
      );
      _selectedTextIndex = _strokes.length - 1;
    });
  }

  Future<void> _editSelectedText() async {
    final idx = _selectedTextIndex;
    final current = _selectedTextStroke;
    if (idx == null || current == null) return;
    final updated = await _showTextInputDialog(
      title: 'Edit Markup Text',
      initialText: current.text,
    );
    if (updated == null || updated.isEmpty || !mounted) return;
    setState(() {
      _strokes[idx] = current.copyWith(text: updated);
    });
  }

  void _onPanStart(DragStartDetails details) {
    final pt = details.localPosition;
    if (_activeTool == MarkupTool.none || _activeTool == MarkupTool.text) {
      return;
    }
    setState(() {
      _selectedTextIndex = null;
      _draftStroke = MarkupStroke(
        tool: _activeTool,
        color: _activeColor,
        points: [pt],
      );
    });
  }

  void _onPanUpdate(DragUpdateDetails details) {
    final draft = _draftStroke;
    if (draft == null) return;
    final pt = details.localPosition;
    setState(() {
      if (draft.tool == MarkupTool.pen) {
        _draftStroke = MarkupStroke(
          tool: draft.tool,
          color: draft.color,
          points: [...draft.points, pt],
        );
      } else {
        final start = draft.points.first;
        _draftStroke = MarkupStroke(
          tool: draft.tool,
          color: draft.color,
          points: [start, pt],
        );
      }
    });
  }

  void _onPanEnd(DragEndDetails details) {
    final draft = _draftStroke;
    if (draft == null) return;
    setState(() {
      _strokes.add(draft);
      _draftStroke = null;
    });
  }

  void _undoStroke() {
    if (_strokes.isEmpty) return;
    setState(() {
      _strokes.removeLast();
      if (_selectedTextIndex != null && _selectedTextIndex! >= _strokes.length) {
        _selectedTextIndex = null;
      }
    });
  }

  Future<void> _saveMarkedUpPhoto() async {
    if (_strokes.isEmpty || _isSavingMarkup) return;
    setState(() {
      _isSavingMarkup = true;
      _selectedTextIndex = null;
    });
    await Future<void>.delayed(const Duration(milliseconds: 30));
    try {
      final boundary =
          _canvasBoundaryKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) return;
      final ui.Image image = await boundary.toImage(pixelRatio: 2.0);
      final ByteData? byteData = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      image.dispose();
      if (byteData == null) return;

      final appDir = await getApplicationDocumentsDirectory();
      final dir = Directory('${appDir.path}/stamped_previews');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final markedFile = File(
        '${dir.path}/FieldStamp_Markup_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await markedFile.writeAsBytes(byteData.buffer.asUint8List());
      await widget.onSaveMarkedUpPhoto(markedFile);

      if (!mounted) return;
      setState(() {
        _clearMarkupState();
        _items.insert(0, markedFile);
        _currentIndex = 0;
      });
      _pageController.jumpToPage(0);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Saved marked-up photo to Camera roll'),
          duration: Duration(seconds: 2),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSavingMarkup = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) {
      return const Scaffold(backgroundColor: Colors.black);
    }

    final nonTextStrokes = <MarkupStroke>[
      for (final s in _strokes)
        if (s.tool != MarkupTool.text) s,
      if (_draftStroke != null) _draftStroke!,
    ];

    final selectedText = _selectedTextStroke;
    final activeSliderSize = selectedText?.fontSize ?? _textSize;
    final activeFont = selectedText?.fontStyle ?? _activeFont;
    final activeThickness = selectedText?.thickness ?? _activeThickness;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: Text('${_currentIndex + 1} / ${_items.length}'),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.share, color: Colors.white),
            tooltip: 'Share Photo',
            onPressed: _shareCurrent,
          ),
          if (_strokes.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.undo, color: Colors.white),
              tooltip: 'Undo Markup',
              onPressed: _undoStroke,
            ),
          if (_strokes.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.check, color: Colors.greenAccent),
              tooltip: 'Save Markup',
              onPressed: _saveMarkedUpPhoto,
            ),
          IconButton(
            icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
            tooltip: 'Delete Photo',
            onPressed: _deleteCurrent,
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: RepaintBoundary(
              key: _canvasBoundaryKey,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  PageView.builder(
                    controller: _pageController,
                    physics: _activeTool == MarkupTool.none
                        ? const PageScrollPhysics()
                        : const NeverScrollableScrollPhysics(),
                    itemCount: _items.length,
                    onPageChanged: (index) => setState(() {
                      _clearMarkupState();
                      _currentIndex = index;
                    }),
                    itemBuilder: (context, index) {
                      return InteractiveViewer(
                        minScale: 1.0,
                        maxScale: 4.0,
                        child: Center(
                          child: Image.file(
                            _items[index],
                            fit: BoxFit.contain,
                          ),
                        ),
                      );
                    },
                  ),
                  if (_activeTool != MarkupTool.none ||
                      nonTextStrokes.isNotEmpty)
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: _activeTool == MarkupTool.none
                            ? HitTestBehavior.translucent
                            : HitTestBehavior.opaque,
                        onTapUp: _activeTool == MarkupTool.text
                            ? (details) => _promptTextAt(details.localPosition)
                            : null,
                        onPanStart: _activeTool == MarkupTool.text
                            ? null
                            : _onPanStart,
                        onPanUpdate: _activeTool == MarkupTool.text
                            ? null
                            : _onPanUpdate,
                        onPanEnd: _activeTool == MarkupTool.text
                            ? null
                            : _onPanEnd,
                        child: CustomPaint(
                          painter: _MarkupPainter(strokes: nonTextStrokes),
                        ),
                      ),
                    ),
                  for (int i = 0; i < _strokes.length; i++)
                    if (_strokes[i].tool == MarkupTool.text &&
                        _strokes[i].points.isNotEmpty)
                      Positioned(
                        left: _strokes[i].points.first.dx,
                        top: _strokes[i].points.first.dy,
                        child: GestureDetector(
                          onTap: () {
                            setState(() {
                              _selectedTextIndex = i;
                              _textSize = _strokes[i].fontSize;
                              _activeColor = _strokes[i].color;
                              _activeFont = _strokes[i].fontStyle;
                              _activeThickness = _strokes[i].thickness;
                            });
                          },
                          onDoubleTap: () {
                            setState(() => _selectedTextIndex = i);
                            _editSelectedText();
                          },
                          onPanUpdate: (details) {
                            setState(() {
                              _selectedTextIndex = i;
                              final oldPt = _strokes[i].points.first;
                              _strokes[i] = _strokes[i].copyWith(
                                points: [oldPt + details.delta],
                              );
                            });
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: _selectedTextIndex == i
                                ? BoxDecoration(
                                    border: Border.all(
                                      color: Colors.cyanAccent,
                                      width: 1.5,
                                    ),
                                    borderRadius: BorderRadius.circular(4),
                                    color: Colors.black38,
                                  )
                                : null,
                            child: Text(
                              _strokes[i].text,
                              style: TextStyle(
                                color: _strokes[i].color,
                                fontSize: _strokes[i].fontSize,
                                fontFamily: _strokes[i].fontStyle.fontFamily,
                                fontWeight: _strokes[i].thickness.fontWeight,
                                shadows: const [
                                  Shadow(
                                    blurRadius: 3,
                                    color: Colors.black,
                                    offset: Offset(1, 1),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            bottom: true,
            child: Container(
              color: Colors.black,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_activeTool == MarkupTool.text || selectedText != null) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          Text(
                            'Size: ${activeSliderSize.round()}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          Expanded(
                            child: Slider(
                              value: activeSliderSize.clamp(12, 56),
                              min: 12,
                              max: 56,
                              onChanged: (v) {
                                setState(() {
                                  _textSize = v;
                                  final idx = _selectedTextIndex;
                                  if (idx != null &&
                                      idx >= 0 &&
                                      idx < _strokes.length &&
                                      _strokes[idx].tool == MarkupTool.text) {
                                    _strokes[idx] = _strokes[idx].copyWith(
                                      fontSize: v,
                                    );
                                  }
                                });
                              },
                            ),
                          ),
                          if (selectedText != null)
                            TextButton.icon(
                              onPressed: _editSelectedText,
                              icon: const Icon(Icons.edit_note, size: 18),
                              label: const Text('Edit'),
                            ),
                        ],
                      ),
                    ),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 2,
                      ),
                      child: Row(
                        children: [
                          for (final font in MarkupFontStyle.values) ...[
                            ChoiceChip(
                              selected: activeFont == font,
                              label: Text(
                                font.label,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontFamily: font.fontFamily,
                                ),
                              ),
                              onSelected: (_) {
                                setState(() {
                                  _activeFont = font;
                                  final idx = _selectedTextIndex;
                                  if (idx != null &&
                                      idx >= 0 &&
                                      idx < _strokes.length &&
                                      _strokes[idx].tool == MarkupTool.text) {
                                    _strokes[idx] = _strokes[idx].copyWith(
                                      fontStyle: font,
                                    );
                                  }
                                });
                              },
                            ),
                            const SizedBox(width: 6),
                          ],
                          const SizedBox(width: 6),
                          for (final thick in MarkupThickness.values) ...[
                            ChoiceChip(
                              selected: activeThickness == thick,
                              label: Text(
                                thick.label,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: thick.fontWeight,
                                ),
                              ),
                              onSelected: (_) {
                                setState(() {
                                  _activeThickness = thick;
                                  final idx = _selectedTextIndex;
                                  if (idx != null &&
                                      idx >= 0 &&
                                      idx < _strokes.length &&
                                      _strokes[idx].tool == MarkupTool.text) {
                                    _strokes[idx] = _strokes[idx].copyWith(
                                      thickness: thick,
                                    );
                                  }
                                });
                              },
                            ),
                            const SizedBox(width: 6),
                          ],
                        ],
                      ),
                    ),
                  ],
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        _toolChip(MarkupTool.none, Icons.pan_tool, 'View'),
                        const SizedBox(width: 6),
                        _toolChip(MarkupTool.pen, Icons.edit, 'Pen'),
                        const SizedBox(width: 6),
                        _toolChip(
                          MarkupTool.circle,
                          Icons.circle_outlined,
                          'Circle',
                        ),
                        const SizedBox(width: 6),
                        _toolChip(MarkupTool.arrow, Icons.north_east, 'Arrow'),
                        const SizedBox(width: 6),
                        _toolChip(MarkupTool.text, Icons.title, 'Text'),
                        const SizedBox(width: 12),
                        ..._palette.map((color) {
                          final selected = _activeColor == color;
                          return GestureDetector(
                            onTap: () {
                              setState(() {
                                _activeColor = color;
                                final idx = _selectedTextIndex;
                                if (idx != null &&
                                    idx >= 0 &&
                                    idx < _strokes.length &&
                                    _strokes[idx].tool == MarkupTool.text) {
                                  _strokes[idx] = _strokes[idx].copyWith(
                                    color: color,
                                  );
                                }
                              });
                            },
                            child: Container(
                              width: 26,
                              height: 26,
                              margin: const EdgeInsets.only(right: 6),
                              decoration: BoxDecoration(
                                color: color,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: selected ? Colors.white : Colors.black54,
                                  width: selected ? 3 : 1,
                                ),
                              ),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                  if (_items.length > 1)
                    SizedBox(
                      height: 70,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        itemCount: _items.length,
                        itemBuilder: (context, index) {
                          final selected = index == _currentIndex;
                          return GestureDetector(
                            onTap: () {
                              _pageController.animateToPage(
                                index,
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOut,
                              );
                            },
                            child: Container(
                              width: 54,
                              margin: const EdgeInsets.only(right: 8),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: selected ? Colors.blue : Colors.white24,
                                  width: selected ? 2.5 : 1,
                                ),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: Image.file(
                                  _items[index],
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolChip(MarkupTool tool, IconData icon, String label) {
    final selected = _activeTool == tool;
    return ChoiceChip(
      selected: selected,
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16),
          const SizedBox(width: 4),
          Text(label, style: const TextStyle(fontSize: 12)),
        ],
      ),
      onSelected: (_) => setState(() => _activeTool = tool),
    );
  }
}

class _MarkupPainter extends CustomPainter {
  final List<MarkupStroke> strokes;

  _MarkupPainter({required this.strokes});

  @override
  void paint(Canvas canvas, Size size) {
    for (final stroke in strokes) {
      if (stroke.points.isEmpty) continue;
      final paint = Paint()
        ..color = stroke.color
        ..strokeWidth = 3.5
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      switch (stroke.tool) {
        case MarkupTool.none:
        case MarkupTool.text:
          break;
        case MarkupTool.pen:
          if (stroke.points.length == 1) {
            canvas.drawCircle(stroke.points.first, 2.0, paint);
          } else {
            final path = Path()
              ..moveTo(stroke.points.first.dx, stroke.points.first.dy);
            for (var i = 1; i < stroke.points.length; i++) {
              path.lineTo(stroke.points[i].dx, stroke.points[i].dy);
            }
            canvas.drawPath(path, paint);
          }
        case MarkupTool.circle:
          if (stroke.points.length >= 2) {
            final rect = Rect.fromPoints(
              stroke.points.first,
              stroke.points.last,
            );
            canvas.drawOval(rect, paint);
          }
        case MarkupTool.arrow:
          if (stroke.points.length >= 2) {
            final start = stroke.points.first;
            final end = stroke.points.last;
            canvas.drawLine(start, end, paint);

            final angle = math.atan2(end.dy - start.dy, end.dx - start.dx);
            const headLen = 14.0;
            const spread = 0.5;
            final p1 = Offset(
              end.dx - headLen * math.cos(angle - spread),
              end.dy - headLen * math.sin(angle - spread),
            );
            final p2 = Offset(
              end.dx - headLen * math.cos(angle + spread),
              end.dy - headLen * math.sin(angle + spread),
            );
            canvas.drawLine(end, p1, paint);
            canvas.drawLine(end, p2, paint);
          }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MarkupPainter oldDelegate) => true;
}

class StampSettingsScreen extends StatefulWidget {
  final StampSettings initialSettings;

  const StampSettingsScreen({super.key, required this.initialSettings});

  @override
  State<StampSettingsScreen> createState() => _StampSettingsScreenState();
}

class _StampSettingsScreenState extends State<StampSettingsScreen> {
  late StampSettings _draft;

  @override
  void initState() {
    super.initState();
    _draft = widget.initialSettings;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Stamp Settings'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(_draft),
            child: const Text('Save'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SwitchListTile(
            title: const Text('Show Compass'),
            value: _draft.showCompass,
            onChanged: (v) =>
                setState(() => _draft = _draft.copyWith(showCompass: v)),
          ),
          SwitchListTile(
            title: const Text('Show Address'),
            value: _draft.showAddress,
            onChanged: (v) =>
                setState(() => _draft = _draft.copyWith(showAddress: v)),
          ),
          SwitchListTile(
            title: const Text('24-Hour Time'),
            value: _draft.use24HourTime,
            onChanged: (v) =>
                setState(() => _draft = _draft.copyWith(use24HourTime: v)),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<GpsFormat>(
            initialValue: _draft.gpsFormat,
            decoration: const InputDecoration(
              labelText: 'GPS Format',
              border: OutlineInputBorder(),
            ),
            items: GpsFormat.values
                .map((g) => DropdownMenuItem(value: g, child: Text(g.label)))
                .toList(),
            onChanged: (v) {
              if (v != null) {
                setState(() => _draft = _draft.copyWith(gpsFormat: v));
              }
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<StampPosition>(
            initialValue: _draft.stampPosition,
            decoration: const InputDecoration(
              labelText: 'Stamp Position',
              border: OutlineInputBorder(),
            ),
            items: StampPosition.values
                .map((p) => DropdownMenuItem(value: p, child: Text(p.label)))
                .toList(),
            onChanged: (v) {
              if (v != null) {
                setState(() => _draft = _draft.copyWith(stampPosition: v));
              }
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<VideoQualityOption>(
            initialValue: _draft.videoQuality,
            decoration: const InputDecoration(
              labelText: 'Video Quality',
              border: OutlineInputBorder(),
            ),
            items: VideoQualityOption.values
                .map((q) => DropdownMenuItem(value: q, child: Text(q.label)))
                .toList(),
            onChanged: (v) {
              if (v != null) {
                setState(() => _draft = _draft.copyWith(videoQuality: v));
              }
            },
          ),
          const SizedBox(height: 20),
          Text('Logo Opacity: ${_draft.logoOpacityPercent}%'),
          Slider(
            value: _draft.logoOpacityPercent.toDouble(),
            min: 0,
            max: 100,
            divisions: 20,
            onChanged: (v) => setState(
              () => _draft = _draft.copyWith(logoOpacityPercent: v.round()),
            ),
          ),
          Text('Box Opacity: ${_draft.boxOpacityPercent}%'),
          Slider(
            value: _draft.boxOpacityPercent.toDouble(),
            min: 0,
            max: 100,
            divisions: 20,
            onChanged: (v) => setState(
              () => _draft = _draft.copyWith(boxOpacityPercent: v.round()),
            ),
          ),
        ],
      ),
    );
  }
}