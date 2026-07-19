// import 'dart:convert';

// import 'package:file_picker/file_picker.dart';
// import 'package:flutter/material.dart';
// import 'package:http/http.dart' as http;

// /// First PolicyLens screen: select a PDF and create a server-side document.
// ///
// /// Add `file_picker` and `http` to pubspec.yaml before compiling this screen.
// class PolicyUploadScreen extends StatefulWidget {
//   const PolicyUploadScreen({
//     required this.repository,
//     required this.onUploadCompleted,
//     super.key,
//   });

//   final PolicyRepository repository;
//   final ValueChanged<UploadedPolicy> onUploadCompleted;

//   @override
//   State<PolicyUploadScreen> createState() => _PolicyUploadScreenState();
// }

// class _PolicyUploadScreenState extends State<PolicyUploadScreen> {
//   PlatformFile? _selectedFile;
//   bool _isUploading = false;
//   String? _errorMessage;

//   Future<void> _selectPdf() async {
//     setState(() => _errorMessage = null);
//     final result = await FilePicker.platform.pickFiles(
//       type: FileType.custom,
//       allowedExtensions: const ['pdf'],
//       withData: true,
//     );
//     if (result == null || result.files.isEmpty) return;

//     final file = result.files.single;
//     if (file.bytes == null) {
//       setState(() => _errorMessage = 'Unable to access the selected PDF.');
//       return;
//     }
//     if (file.size == 0 || file.size > 25 * 1024 * 1024) {
//       setState(() => _errorMessage = 'Choose a PDF smaller than 25 MB.');
//       return;
//     }
//     setState(() => _selectedFile = file);
//   }

//   Future<void> _upload() async {
//     final selectedFile = _selectedFile;
//     if (selectedFile?.bytes == null || _isUploading) return;

//     setState(() {
//       _isUploading = true;
//       _errorMessage = null;
//     });
//     try {
//       final policy = await widget.repository.uploadPdf(selectedFile!);
//       if (!mounted) return;
//       widget.onUploadCompleted(policy);
//     } on PolicyRepositoryException catch (error) {
//       if (mounted) setState(() => _errorMessage = error.userMessage);
//     } on Exception {
//       if (mounted) {
//         setState(() => _errorMessage = 'Upload failed. Check your connection and try again.');
//       }
//     } finally {
//       if (mounted) setState(() => _isUploading = false);
//     }
//   }

//   @override
//   Widget build(BuildContext context) {
//     final colorScheme = Theme.of(context).colorScheme;
//     return Scaffold(
//       appBar: AppBar(title: const Text('Add insurance policy')),
//       body: SafeArea(
//         child: LayoutBuilder(
//           builder: (context, constraints) {
//             final contentWidth = constraints.maxWidth > 680 ? 560.0 : double.infinity;
//             return Center(
//               child: SingleChildScrollView(
//                 padding: const EdgeInsets.all(24),
//                 child: ConstrainedBox(
//                   constraints: BoxConstraints(maxWidth: contentWidth),
//                   child: Column(
//                     crossAxisAlignment: CrossAxisAlignment.stretch,
//                     children: [
//                       Text('Understand your cover', style: Theme.of(context).textTheme.headlineMedium),
//                       const SizedBox(height: 12),
//                       Text(
//                         'Upload your health-insurance policy. PolicyLens will extract its clauses and prepare a clear dashboard.',
//                         style: Theme.of(context).textTheme.bodyLarge,
//                       ),
//                       const SizedBox(height: 32),
//                       Semantics(
//                         button: true,
//                         label: 'Select a policy PDF',
//                         child: Card(
//                           clipBehavior: Clip.antiAlias,
//                           child: InkWell(
//                             onTap: _isUploading ? null : _selectPdf,
//                             child: Padding(
//                               padding: const EdgeInsets.all(24),
//                               child: Column(
//                                 children: [
//                                   Icon(Icons.picture_as_pdf_outlined, size: 48, color: colorScheme.primary),
//                                   const SizedBox(height: 16),
//                                   Text(
//                                     _selectedFile?.name ?? 'Choose a PDF policy document',
//                                     textAlign: TextAlign.center,
//                                     style: Theme.of(context).textTheme.titleMedium,
//                                   ),
//                                   const SizedBox(height: 8),
//                                   Text(
//                                     _selectedFile == null
//                                         ? 'PDF only · maximum 25 MB'
//                                         : _formatFileSize(_selectedFile!.size),
//                                     style: Theme.of(context).textTheme.bodyMedium,
//                                   ),
//                                 ],
//                               ),
//                             ),
//                           ),
//                         ),
//                       ),
//                       if (_errorMessage case final message?) ...[
//                         const SizedBox(height: 16),
//                         Text(message, style: TextStyle(color: colorScheme.error)),
//                       ],
//                       const SizedBox(height: 24),
//                       FilledButton.icon(
//                         onPressed: _selectedFile == null || _isUploading ? null : _upload,
//                         icon: _isUploading
//                             ? const SizedBox.square(
//                                 dimension: 18,
//                                 child: CircularProgressIndicator(strokeWidth: 2),
//                               )
//                             : const Icon(Icons.upload_file_outlined),
//                         label: Text(_isUploading ? 'Uploading…' : 'Upload and analyse'),
//                       ),
//                       const SizedBox(height: 20),
//                       Text(
//                         'Your document is encrypted in transit and used only to provide this analysis.',
//                         textAlign: TextAlign.center,
//                         style: Theme.of(context).textTheme.bodySmall,
//                       ),
//                     ],
//                   ),
//                 ),
//               ),
//             );
//           },
//         ),
//       ),
//     );
//   }
// }

// abstract interface class PolicyRepository {
//   Future<UploadedPolicy> uploadPdf(PlatformFile pdf);
// }

// class ApiPolicyRepository implements PolicyRepository {
//   ApiPolicyRepository({required Uri baseUri, http.Client? client})
//       : _baseUri = baseUri,
//         _client = client ?? http.Client();

//   final Uri _baseUri;
//   final http.Client _client;

//   @override
//   Future<UploadedPolicy> uploadPdf(PlatformFile pdf) async {
//     final request = http.MultipartRequest('POST', _baseUri.resolve('/documents'));
//     final bytes = pdf.bytes;
//     if (bytes == null) {
//       throw const PolicyRepositoryException('Unable to read the selected PDF.');
//     }
//     request.files.add(http.MultipartFile.fromBytes('file', bytes, filename: pdf.name));

//     try {
//       final response = await _client.send(request).timeout(const Duration(seconds: 60));
//       final body = await response.stream.bytesToString();
//       if (response.statusCode != 201) {
//         throw PolicyRepositoryException.fromHttp(response.statusCode, body);
//       }
//       return UploadedPolicy.fromJson(body);
//     } on PolicyRepositoryException {
//       rethrow;
//     } on Exception catch (error) {
//       throw PolicyRepositoryException('Could not reach PolicyLens.', cause: error);
//     }
//   }

//   void dispose() => _client.close();
// }

// class UploadedPolicy {
//   const UploadedPolicy({required this.documentId, required this.status});

//   final String documentId;
//   final String status;

//   factory UploadedPolicy.fromJson(String body) {
//     final decoded = jsonDecode(body);
//     if (decoded is! Map<String, dynamic>) {
//       throw const FormatException('Invalid upload response');
//     }
//     final id = decoded['document_id'];
//     final status = decoded['status'];
//     if (id is! String || id.isEmpty || status is! String || status.isEmpty) {
//       throw const FormatException('Invalid upload response');
//     }
//     return UploadedPolicy(documentId: id, status: status);
//   }
// }

// class PolicyRepositoryException implements Exception {
//   const PolicyRepositoryException(this.userMessage, {this.cause});

//   final String userMessage;
//   final Object? cause;

//   factory PolicyRepositoryException.fromHttp(int statusCode, String _) => switch (statusCode) {
//         400 || 413 || 415 => const PolicyRepositoryException('Select a valid PDF smaller than 25 MB.'),
//         401 || 403 => const PolicyRepositoryException('Please sign in again before uploading.'),
//         _ => const PolicyRepositoryException('The policy could not be uploaded. Please try again.'),
//       };
// }

// String _formatFileSize(int bytes) => '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// First PolicyLens screen: select a PDF and create a server-side document.
class PolicyUploadScreen extends StatefulWidget {
  const PolicyUploadScreen({
    required this.repository,
    required this.onUploadCompleted,
    super.key,
  });

  final PolicyRepository repository;
  final ValueChanged<UploadedPolicy> onUploadCompleted;

  @override
  State<PolicyUploadScreen> createState() => _PolicyUploadScreenState();
}

class _PolicyUploadScreenState extends State<PolicyUploadScreen> {
  PlatformFile? _selectedFile;
  bool _isUploading = false;
  String? _errorMessage;

  Future<void> _selectPdf() async {
    setState(() => _errorMessage = null);

    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
      withData: true,
    );

    if (result == null || result.files.isEmpty) {
      return;
    }

    final file = result.files.single;

    if (file.bytes == null) {
      setState(() {
        _errorMessage = 'Unable to access the selected PDF.';
      });
      return;
    }

    if (file.size == 0) {
      setState(() {
        _errorMessage = 'The selected PDF is empty.';
      });
      return;
    }

    if (file.size > 25 * 1024 * 1024) {
      setState(() {
        _errorMessage = 'Choose a PDF smaller than 25 MB.';
      });
      return;
    }

    setState(() {
      _selectedFile = file;
      _errorMessage = null;
    });
  }

  Future<void> _upload() async {
    if (_isUploading) return;

    final file = _selectedFile;

    if (file == null || file.bytes == null) {
      setState(() {
        _errorMessage = 'Please select a PDF first.';
      });
      return;
    }

    setState(() {
      _isUploading = true;
      _errorMessage = null;
    });

    try {
      final uploaded = await widget.repository.uploadPdf(file);

      if (!mounted) return;

      widget.onUploadCompleted(uploaded);
    } on PolicyRepositoryException catch (e) {
      if (!mounted) return;

      setState(() {
        _errorMessage = e.userMessage;
      });
    } catch (e) {
      debugPrint(e.toString());

      if (!mounted) return;

      setState(() {
        _errorMessage =
            'Unexpected error occurred while uploading the policy.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isUploading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Add insurance policy'),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Understand your cover',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Upload your health-insurance policy. PolicyLens will analyse the document and prepare a dashboard.',
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 30),

                  Card(
                    child: InkWell(
                      onTap: _isUploading ? null : _selectPdf,
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          children: [
                            Icon(
                              Icons.picture_as_pdf,
                              size: 52,
                              color: colorScheme.primary,
                            ),
                            const SizedBox(height: 16),
                            Text(
                              _selectedFile?.name ??
                                  'Choose a PDF policy document',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _selectedFile == null
                                  ? 'PDF only • Maximum 25 MB'
                                  : _formatFileSize(_selectedFile!.size),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  if (_errorMessage != null) ...[
                    const SizedBox(height: 16),
                    Card(
                      color: colorScheme.errorContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          _errorMessage!,
                          style: TextStyle(
                            color: colorScheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ),
                  ],

                  const SizedBox(height: 24),

                  FilledButton.icon(
                    onPressed:
                        (_selectedFile == null || _isUploading) ? null : _upload,
                    icon: _isUploading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.upload_file),
                    label: Text(
                      _isUploading
                          ? 'Uploading...'
                          : 'Upload and analyse',
                    ),
                  ),

                  const SizedBox(height: 20),

                  Text(
                    'Your document is encrypted in transit and used only for this analysis.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

abstract interface class PolicyRepository {
  Future<UploadedPolicy> uploadPdf(PlatformFile pdf);
}

class ApiPolicyRepository implements PolicyRepository {
  ApiPolicyRepository({
    required Uri baseUri,
    http.Client? client,
  })  : _baseUri = baseUri,
        _client = client ?? http.Client();

  final Uri _baseUri;
  final http.Client _client;

  @override
  Future<UploadedPolicy> uploadPdf(PlatformFile pdf) async {
    final bytes = pdf.bytes;

    if (bytes == null) {
      throw const PolicyRepositoryException(
        'Unable to read the selected PDF.',
      );
    }

    final request = http.MultipartRequest(
      'POST',
      _baseUri.resolve('/documents'),
    );

    request.files.add(
      http.MultipartFile.fromBytes(
        'file',
        bytes,
        filename: pdf.name,
      ),
    );

    debugPrint('Uploading ${pdf.name}');
    debugPrint('Size: ${pdf.size} bytes');
    debugPrint('URL: ${request.url}');

    final streamed =
        await _client.send(request).timeout(const Duration(seconds: 60));

    final body = await streamed.stream.bytesToString();

    debugPrint('HTTP ${streamed.statusCode}');
    debugPrint(body);

    if (streamed.statusCode != 201) {
      throw PolicyRepositoryException.fromHttp(
        streamed.statusCode,
        body,
      );
    }

    return UploadedPolicy.fromJson(body);
  }

  void dispose() => _client.close();
}

class UploadedPolicy {
  const UploadedPolicy({
    required this.documentId,
    required this.status,
  });

  final String documentId;
  final String status;

  factory UploadedPolicy.fromJson(String body) {
    final decoded = jsonDecode(body) as Map<String, dynamic>;

    return UploadedPolicy(
      documentId: decoded['document_id'],
      status: decoded['status'],
    );
  }
}

class PolicyRepositoryException implements Exception {
  const PolicyRepositoryException(
    this.userMessage, {
    this.cause,
  });

  final String userMessage;
  final Object? cause;

  factory PolicyRepositoryException.fromHttp(
    int statusCode,
    String body,
  ) {
    debugPrint('Server Response:');
    debugPrint(body);

    try {
      final json = jsonDecode(body);

      if (json is Map &&
          json['detail'] != null &&
          json['detail'].toString().isNotEmpty) {
        return PolicyRepositoryException(json['detail'].toString());
      }
    } catch (_) {}

    switch (statusCode) {
      case 400:
        return const PolicyRepositoryException(
          'Invalid upload request.',
        );

      case 401:
      case 403:
        return const PolicyRepositoryException(
          'Authentication failed.',
        );

      case 413:
        return const PolicyRepositoryException(
          'PDF exceeds the 25 MB limit.',
        );

      case 415:
        return const PolicyRepositoryException(
          'Only PDF files are supported.',
        );

      case 429:
        return const PolicyRepositoryException(
          'AI quota exceeded. Please check your OpenAI billing.',
        );

      case 500:
      case 502:
      case 503:
        return const PolicyRepositoryException(
          'Server error. Please try again later.',
        );

      default:
        return PolicyRepositoryException(
          'HTTP $statusCode\n$body',
        );
    }
  }
}

String _formatFileSize(int bytes) =>
    '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';