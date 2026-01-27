import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';

class PdfViewerScreen extends StatefulWidget {
  final String pdfUrl;
  final String title;

  const PdfViewerScreen({
    super.key,
    required this.pdfUrl,
    required this.title,
  });

  @override
  _PdfViewerScreenState createState() => _PdfViewerScreenState();
}

class _PdfViewerScreenState extends State<PdfViewerScreen> {
  bool _isDownloading = false;
  double _downloadProgress = 0.0;
  bool _isAlreadyDownloaded = false;
  String? _cachedFilePath;

  @override
  void initState() {
    super.initState();
    _checkIfAlreadyDownloaded();
  }

  Future<void> _checkIfAlreadyDownloaded() async {
    final downloadsDir = await getDownloadsDirectory();
    if (downloadsDir != null) {
      final dirPath = '${downloadsDir.path}/PDFs';
      final directory = Directory(dirPath);

      if (await directory.exists()) {
        final fileName = _generateFileName();
        final filePath = '$dirPath/$fileName';
        final file = File(filePath);

        if (await file.exists()) {
          if (mounted) {
            setState(() {
              _isAlreadyDownloaded = true;
              _cachedFilePath = filePath;
            });
          }
        }
      }
    }
  }

  Future<void> _showDownloadConfirmation() async {
    // If already downloaded, show different dialog
    if (_isAlreadyDownloaded && _cachedFilePath != null) {
      await _showAlreadyDownloadedDialog(_cachedFilePath!);
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Download PDF'),
        content: Text('Do you want to download "${widget.title}" to your device?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).primaryColor,
            ),
            child: Text('Download'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await _downloadPdf();
    }
  }

  Future<bool> _checkAndRequestPermission() async {
    try {
      var status = await Permission.storage.status;
      if (status.isGranted) return true;

      if (status.isDenied || status.isRestricted) {
        status = await Permission.storage.request();
        status = await Permission.photos.request();
        return status.isGranted;
      }

      return false;
    } catch (e) {
      print('Permission error: $e');
      return false;
    }
  }

  Future<void> _downloadPdf() async {
    // Request storage permission first
    final permissionStatus = await _checkAndRequestPermission();
    if (permissionStatus) {
      return;
    }

    setState(() {
      _isDownloading = true;
      _downloadProgress = 0.0;
    });

    try {
      // Get downloads directory
      final Directory? downloadsDir = await getDownloadsDirectory();
      if (downloadsDir == null) {
        throw Exception('Cannot access download directory');
      }

      // Create PDFs folder if it doesn't exist
      final String dirPath = '${downloadsDir.path}/PDFs';
      await Directory(dirPath).create(recursive: true);

      // Extract filename from URL
      String fileName = _generateFileName();
      final String filePath = '$dirPath/$fileName';

      // Check if file already exists
      final existingFile = File(filePath);
      if (await existingFile.exists()) {
        // File already exists, show success immediately
        if (mounted) {
          setState(() {
            _isAlreadyDownloaded = true;
            _cachedFilePath = filePath;
          });
        }
        await OpenFile.open(filePath);
        return;
      }

      // Download file using Dio with fast options
      final Dio dio = Dio();
      await dio.download(
        widget.pdfUrl,
        filePath,
        onReceiveProgress: (received, total) {
          if (total != -1 && mounted) {
            setState(() {
              _downloadProgress = received / total;
            });
          }
        },
        options: Options(
          headers: {
            'Accept': 'application/pdf',
            'Connection': 'keep-alive',
          },
          receiveTimeout: Duration(seconds: 30),
          sendTimeout: Duration(seconds: 30),
        ),
        deleteOnError: true,
      );

      // Update state
      if (mounted) {
        setState(() {
          _isAlreadyDownloaded = true;
          _cachedFilePath = filePath;
        });
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('PDF downloaded successfully!'),
          duration: Duration(seconds: 2),
        ),
      );

      // Open the file
      await Future.delayed(Duration(milliseconds: 500));
      await OpenFile.open(filePath);

    } finally {
      if (mounted) {
        setState(() {
          _isDownloading = false;
        });
      }
    }
  }

  Future<void> _showAlreadyDownloadedDialog(String filePath) async {
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('File Already Downloaded'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('"${widget.title}" is already downloaded on your device.'),
            SizedBox(height: 8),
            Text(
              'Location:',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            Text(
              'Downloads/PDFs/${filePath.split('/').last}',
              style: TextStyle(fontSize: 12, color: Colors.grey),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop('open'),
            child: Text('Open File'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop('redownload'),
            child: Text('Download Again'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop('close'),
            child: Text('Close'),
          ),
        ],
      ),
    );

    if (action == 'open' && _cachedFilePath != null) {
      await OpenFile.open(_cachedFilePath!);
    } else if (action == 'redownload') {
      // Force re-download
      if (mounted) {
        setState(() {
          _isAlreadyDownloaded = false;
          _cachedFilePath = null;
        });
      }
      await _downloadPdf();
    }
  }


  String _generateFileName() {
    // Use URL as primary source for consistency
    if (widget.pdfUrl.contains('/')) {
      final urlFileName = widget.pdfUrl.split('/').last;
      if (urlFileName.contains('.pdf')) {
        // Clean filename
        final baseName = urlFileName.split('?').first;
        if (baseName.isNotEmpty && baseName.endsWith('.pdf')) {
          return baseName;
        }
      }
    }

    // Fallback: Clean title + timestamp
    String cleanTitle = widget.title
        .replaceAll(RegExp(r'[^\w\s.-]'), '_')
        .replaceAll(' ', '_')
        .replaceAll(RegExp(r'_+'), '_'); // Remove multiple underscores

    return '${cleanTitle}_${DateTime.now().millisecondsSinceEpoch}.pdf';
  }

  void _showPermissionDeniedDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Permission Required'),
        content: Text('Storage permission is required to download files. Please grant permission in settings.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              openAppSettings();
            },
            child: Text('Open Settings'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.title,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 16,
            color: Colors.black,
          ),
        ),
        leading: IconButton(
          icon: Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          // Download button with status indicator
          Stack(
            alignment: Alignment.center,
            children: [
              IconButton(
                icon: Icon(
                  _isAlreadyDownloaded
                      ? Icons.download_done
                      : _isDownloading
                      ? Icons.download_done
                      : Icons.download,
                  color: _isAlreadyDownloaded
                      ? Colors.green
                      : _isDownloading
                      ? Colors.grey
                      : null,
                ),
                onPressed: _isDownloading ? null : _showDownloadConfirmation,
                tooltip: _isAlreadyDownloaded
                    ? 'Already Downloaded - Tap to open'
                    : 'Download PDF',
              ),
              if (_isDownloading)
                CircularProgressIndicator(
                  value: _downloadProgress,
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
            ],
          ),
        ],
      ),
      body: Stack(
        children: [
          SfPdfViewer.network(
            widget.pdfUrl,
            canShowHyperlinkDialog: true,
            onDocumentLoaded: (PdfDocumentLoadedDetails details) {
              debugPrint("PDF loaded successfully");
            },
            onDocumentLoadFailed: (PdfDocumentLoadFailedDetails details) {
              debugPrint("PDF load failed: ${details.error}");
            },
          ),
          // Download progress overlay
          if (_isDownloading)
            Container(
              color: Colors.black54,
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircularProgressIndicator(
                      value: _downloadProgress,
                      backgroundColor: Colors.white30,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.blue),
                    ),
                    SizedBox(height: 16),
                    Text(
                      'Downloading: ${(_downloadProgress * 100).toStringAsFixed(1)}%',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Saving to Downloads/PDFs...',
                      style: TextStyle(color: Colors.white70),
                    ),
                  ],
                ),
              ),
            ),
          // Already downloaded indicator
          if (_isAlreadyDownloaded && !_isDownloading)
            Positioned(
              bottom: 20,
              right: 20,
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.green.withOpacity(0.9),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.download_done, color: Colors.white, size: 16),
                    SizedBox(width: 6),
                    Text(
                      'Downloaded',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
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
}