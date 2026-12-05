import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:gal/gal.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: Colors.black,
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF2B6CB0),
          secondary: Color(0xFF4FD1C5),
        ),
      ),
      home: const FieldStampHomePage(),
    );
  }
}

class FieldStampHomePage extends StatefulWidget {
  const FieldStampHomePage({super.key});

  @override
  State<FieldStampHomePage> createState() => _FieldStampHomePageState();
}

class _FieldStampHomePageState extends State<FieldStampHomePage>
    with WidgetsBindingObserver {
  final GlobalKey _stampBoundaryKey = GlobalKey();
  final TextEditingController _noteController = TextEditingController();

  List<CameraDescription> _cameras = const [];
  CameraController? _controller;
  int _cameraIndex = 0;

  bool _isInitializing = false;
  String? _statusMessage;

  // Flash state — safely falls back to false on devices without flash hardware
  bool _hasFlash = false;
  FlashMode _flashMode = FlashMode.off;

  // Capture mode
  bool _isVideoMode = false;
  bool _isRecordingVideo = false;
  bool _isCapturingPhoto = false;
  DateTime? _recordingStartTime;
  Timer? _recordingTimer;

  // Stamp metadata
  DateTime _now = DateTime.now();
  Timer? _clockTimer;
  Position? _position;
  String _addressText = 'Locating address...';
  String _projectLabel = 'FieldStampFlutter';
  bool _showElipsisLogo = true;
  File? _lastCapturedFile;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadSettings();
    _startClock();
    _initCameraAndLocation();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clockTimer?.cancel();
    _recordingTimer?.cancel();
    _noteController.dispose();
    _controller?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      if (_isRecordingVideo) {
        _stopVideoRecording();
      }
      controller?.dispose();
      _controller = null;
    } else if (state == AppLifecycleState.resumed) {
      _startClock();
      _initCameraAndLocation();
    }
  }

  void _startClock() {
    _clockTimer?.cancel();
    _now = DateTime.now();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() {
          _now = DateTime.now();
        });
      }
    });
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _projectLabel = prefs.getString('project_label') ?? 'FieldStampFlutter';
      _showElipsisLogo = prefs.getBool('show_elipsis_logo') ?? true;
    });
  }

  Future<void> _saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('project_label', _projectLabel);
    await prefs.setBool('show_elipsis_logo', _showElipsisLogo);
  }

  Future<void> _initCameraAndLocation() async {
    await _initCamera(_cameraIndex);
    await _refreshLocation();
  }

  Future<void> _initCamera(int index) async {
    if (_isInitializing) return;
    setState(() {
      _isInitializing = true;
      _statusMessage = null;
      _hasFlash = false;
      _flashMode = FlashMode.off;
    });

    try {
      if (_cameras.isEmpty) {
        _cameras = await availableCameras();
      }
      if (_cameras.isEmpty) {
        setState(() {
          _statusMessage = 'No camera detected on this device.';
        });
        return;
      }

      final safeIndex = index.clamp(0, _cameras.length - 1);
      _cameraIndex = safeIndex;

      final previousController = _controller;
      _controller = null;
      await previousController?.dispose();

      final controller = CameraController(
        _cameras[safeIndex],
        ResolutionPreset.high,
        enableAudio: true,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );

      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }

      _controller = controller;
      await _probeAndApplyFlashSupport(controller);

      setState(() {
        _statusMessage = null;
      });
    } on CameraException catch (e) {
      setState(() {
        _statusMessage = e.description ?? 'Camera initialization error.';
      });
    } catch (e) {
      setState(() {
        _statusMessage = 'Unable to start camera: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isInitializing = false;
        });
      }
    }
  }

  /// Safely checks whether the active camera supports flash/torch without
  /// failing camera startup on flashless hardware like iPads.
  Future<void> _probeAndApplyFlashSupport(CameraController controller) async {
    try {
      await controller.setFlashMode(FlashMode.off);
      if (mounted) {
        setState(() {
          _hasFlash = true;
          _flashMode = FlashMode.off;
        });
      }
    } on CameraException {
      if (mounted) {
        setState(() {
          _hasFlash = false;
          _flashMode = FlashMode.off;
        });
      }
    }
  }

  Future<void> _cycleFlashMode() async {
    final controller = _controller;
    if (!_hasFlash || controller == null || !controller.value.isInitialized) {
      return;
    }

    final nextMode = switch (_flashMode) {
      FlashMode.off => FlashMode.auto,
      FlashMode.auto => FlashMode.always,
      FlashMode.always => FlashMode.torch,
      FlashMode.torch => FlashMode.off,
    };

    try {
      await controller.setFlashMode(nextMode);
      if (mounted) {
        setState(() {
          _flashMode = nextMode;
        });
      }
    } on CameraException {
      if (mounted) {
        setState(() {
          _hasFlash = false;
          _flashMode = FlashMode.off;
        });
      }
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2 || _isRecordingVideo) return;
    final nextIndex = (_cameraIndex + 1) % _cameras.length;
    await _initCamera(nextIndex);
  }

  Future<void> _refreshLocation() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted) {
          setState(() => _addressText = 'Location services off');
        }
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) {
          setState(() => _addressText = 'Location permission not granted');
        }
        return;
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      if (!mounted) return;
      setState(() => _position = pos);

      final placemarks = await placemarkFromCoordinates(
        pos.latitude,
        pos.longitude,
      );
      if (placemarks.isNotEmpty && mounted) {
        final p = placemarks.first;
        final street = [p.subThoroughfare, p.thoroughfare]
            .where((part) => part != null && part.trim().isNotEmpty)
            .join(' ');
        final cityState = [p.locality, p.administrativeArea]
            .where((part) => part != null && part.trim().isNotEmpty)
            .join(', ');
        final formatted = [street, cityState]
            .where((part) => part.isNotEmpty)
            .join(', ');
        setState(() {
          _addressText =
              formatted.isNotEmpty ? formatted : 'GPS coordinates recorded';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _addressText = 'Address unavailable');
      }
    }
  }

  Future<void> _captureStampedPhoto() async {
    final controller = _controller;
    if (_isCapturingPhoto ||
        controller == null ||
        !controller.value.isInitialized) {
      return;
    }

    setState(() => _isCapturingPhoto = true);
    try {
      await _refreshLocation();
      await controller.takePicture();

      final boundary = _stampBoundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return;

      final ui.Image image = await boundary.toImage(pixelRatio: 2.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;

      final dir = await getTemporaryDirectory();
      final filename =
          'FieldStamp_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.png';
      final file = File('${dir.path}/$filename');
      await file.writeAsBytes(byteData.buffer.asUint8List());

      await Gal.putImage(file.path);

      if (!mounted) return;
      setState(() {
        _lastCapturedFile = file;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Saved stamped photo: $filename'),
          duration: const Duration(seconds: 2),
        ),
      );
    } on GalException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Photo save error: ${e.type.name}')),
        );
      }
    } on CameraException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.description ?? 'Capture failed.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isCapturingPhoto = false);
      }
    }
  }

  Future<void> _toggleVideoRecording() async {
    if (_isRecordingVideo) {
      await _stopVideoRecording();
    } else {
      await _startVideoRecording();
    }
  }

  Future<void> _startVideoRecording() async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        controller.value.isRecordingVideo) {
      return;
    }

    try {
      await controller.prepareForVideoRecording();
      await controller.startVideoRecording();
      _recordingStartTime = DateTime.now();
      _recordingTimer?.cancel();
      _recordingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
      if (mounted) {
        setState(() => _isRecordingVideo = true);
      }
    } on CameraException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.description ?? 'Could not start video.')),
        );
      }
    }
  }

  Future<void> _stopVideoRecording() async {
    final controller = _controller;
    if (controller == null || !controller.value.isRecordingVideo) return;

    _recordingTimer?.cancel();
    try {
      final xFile = await controller.stopVideoRecording();
      await Gal.putVideo(xFile.path);
      if (mounted) {
        setState(() {
          _isRecordingVideo = false;
          _recordingStartTime = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Saved video to camera roll.'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } on CameraException catch (e) {
      if (mounted) {
        setState(() {
          _isRecordingVideo = false;
          _recordingStartTime = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.description ?? 'Could not stop video.')),
        );
      }
    }
  }

  Future<void> _shareLastPhoto() async {
    final file = _lastCapturedFile;
    if (file == null || !await file.exists()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Capture a photo first to share.')),
        );
      }
      return;
    }
    await Share.shareXFiles([XFile(file.path)], text: _projectLabel);
  }

  void _openSettingsSheet() {
    final labelController = TextEditingController(text: _projectLabel);
    bool logoEnabled = _showElipsisLogo;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1A202C),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'FieldStamp Settings',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: labelController,
                    decoration: const InputDecoration(
                      labelText: 'Header / Project Label',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Show Elipsis Logo on Stamp'),
                    value: logoEnabled,
                    onChanged: (val) => setModalState(() => logoEnabled = val),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () async {
                        setState(() {
                          _projectLabel = labelController.text.trim().isEmpty
                              ? 'FieldStampFlutter'
                              : labelController.text.trim();
                          _showElipsisLogo = logoEnabled;
                        });
                        await _saveSettings();
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      child: const Text('Save'),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  IconData _flashIcon() {
    return switch (_flashMode) {
      FlashMode.off => Icons.flash_off,
      FlashMode.auto => Icons.flash_auto,
      FlashMode.always => Icons.flash_on,
      FlashMode.torch => Icons.highlight,
    };
  }

  String _formatRecordingDuration() {
    final start = _recordingStartTime;
    if (start == null) return '00:00';
    final elapsed = DateTime.now().difference(start);
    final mins = elapsed.inMinutes.remainder(60).toString().padLeft(2, '0');
    final secs = elapsed.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final ready = controller != null && controller.value.isInitialized;
    final timeStr = DateFormat('h:mm:ss a').format(_now);
    final dateStr = DateFormat('EEE MMM d, yyyy').format(_now);
    final latText = _position?.latitude.toStringAsFixed(6) ?? '--.------';
    final lonText = _position?.longitude.toStringAsFixed(6) ?? '--.------';
    final headingVal = _position?.heading;
    final hdgText = (headingVal != null && headingVal >= 0)
        ? '${headingVal.toStringAsFixed(0)}°'
        : '--°';
    final noteText = _noteController.text.trim();

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: RepaintBoundary(
          key: _stampBoundaryKey,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Camera feed or fallback state (never blocked by flash unavailability)
              if (ready)
                Center(child: CameraPreview(controller))
              else
                Container(
                  color: const Color(0xFF0B0F17),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.all(24),
                  child: _isInitializing
                      ? const CircularProgressIndicator()
                      : Text(
                          _statusMessage ?? 'Starting camera...',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 15,
                          ),
                        ),
                ),

              // Top status bar: live clock/date + project label
              Positioned(
                top: 12,
                left: 14,
                right: 14,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '$timeStr  $dateStr  |  $_projectLabel',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (_isRecordingVideo)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.red.shade700,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'REC ${_formatRecordingDuration()}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              // Top-left FieldStamp metadata card with Elipsis logo
              Positioned(
                top: 54,
                left: 14,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 320),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.68),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_showElipsisLogo) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: Image.asset(
                            'assets/images/elipsis_logo.jpg',
                            width: 44,
                            height: 44,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text(
                              'FieldStamp',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            Text(
                              '$dateStr  $timeStr',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 11,
                              ),
                            ),
                            Text(
                              'GPS: $latText, $lonText',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 11,
                              ),
                            ),
                            Text(
                              'HDG: $hdgText',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 11,
                              ),
                            ),
                            Text(
                              _addressText,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                              ),
                            ),
                            if (noteText.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                noteText,
                                style: const TextStyle(
                                  color: Color(0xFF90CDF4),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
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

              // Right-side utility buttons: Flash (only shown when supported),
              // Camera flip, and Settings
              Positioned(
                top: 54,
                right: 14,
                child: Column(
                  children: [
                    if (_hasFlash)
                      CircleAvatar(
                        backgroundColor: Colors.black54,
                        child: IconButton(
                          icon: Icon(_flashIcon(), color: Colors.white),
                          onPressed: _cycleFlashMode,
                        ),
                      ),
                    if (_hasFlash) const SizedBox(height: 10),
                    if (_cameras.length > 1)
                      CircleAvatar(
                        backgroundColor: Colors.black54,
                        child: IconButton(
                          icon: const Icon(
                            Icons.cameraswitch,
                            color: Colors.white,
                          ),
                          onPressed: _switchCamera,
                        ),
                      ),
                    const SizedBox(height: 10),
                    CircleAvatar(
                      backgroundColor: Colors.black54,
                      child: IconButton(
                        icon: const Icon(Icons.settings, color: Colors.white),
                        onPressed: _openSettingsSheet,
                      ),
                    ),
                  ],
                ),
              ),

              // Bottom controls: optional note input, mode toggle, capture, share
              Positioned(
                left: 14,
                right: 14,
                bottom: 14,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: TextField(
                        controller: _noteController,
                        onChanged: (_) => setState(() {}),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                        ),
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          hintText: 'Optional note (blank by default)',
                          hintStyle: TextStyle(color: Colors.white54),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        IconButton(
                          icon: const Icon(
                            Icons.ios_share,
                            color: Colors.white,
                            size: 28,
                          ),
                          onPressed: _shareLastPhoto,
                        ),
                        GestureDetector(
                          onTap: _isVideoMode
                              ? _toggleVideoRecording
                              : _captureStampedPhoto,
                          child: Container(
                            width: 72,
                            height: 72,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 4),
                              color: _isVideoMode
                                  ? (_isRecordingVideo
                                      ? Colors.red
                                      : Colors.red.withValues(alpha: 0.8))
                                  : Colors.white.withValues(alpha: 0.25),
                            ),
                            alignment: Alignment.center,
                            child: _isCapturingPhoto
                                ? const SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      color: Colors.white,
                                    ),
                                  )
                                : Icon(
                                    _isVideoMode
                                        ? (_isRecordingVideo
                                            ? Icons.stop
                                            : Icons.videocam)
                                        : Icons.camera_alt,
                                    color: Colors.white,
                                    size: 30,
                                  ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _isRecordingVideo
                              ? null
                              : () => setState(() => _isVideoMode = !_isVideoMode),
                          icon: Icon(
                            _isVideoMode ? Icons.photo_camera : Icons.videocam,
                            color: Colors.white,
                          ),
                          label: Text(
                            _isVideoMode ? 'Photo' : 'Video',
                            style: const TextStyle(color: Colors.white),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}