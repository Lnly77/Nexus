import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:dart_sentencepiece_tokenizer/dart_sentencepiece_tokenizer.dart';
import 'package:flutter/foundation.dart';
import 'package:onnxruntime/onnxruntime.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/models.dart';
import '../data/repository.dart';

enum SemanticPhase { idle, downloading, loading, ready, indexing, failed }

class SemanticProgress {
  const SemanticProgress({
    this.phase = SemanticPhase.idle,
    this.fraction = 0,
    this.indexed = 0,
    this.total = 0,
    this.error,
  });

  final SemanticPhase phase;
  final double fraction;
  final int indexed;
  final int total;
  final String? error;
}

class SemanticHit {
  const SemanticHit(this.note, this.score);
  final Note note;
  final double score;
}

/// Opt-in, on-device multilingual search. Notes are never sent to the model host.
class SemanticSearchService {
  SemanticSearchService._(this._directoryProvider);

  static final instance = SemanticSearchService._(_defaultDirectory);

  @visibleForTesting
  SemanticSearchService.forDirectory(Directory directory)
    : _directoryProvider = _directoryAt(directory);

  static const modelId = 'multilingual-e5-small-int8-761b726d';
  static const _revision = '761b726dd34fb83930e26aab4e9ac3899aa1fa78';
  static const _repo = 'https://huggingface.co/Xenova/multilingual-e5-small';
  static const _modelFile = 'model_quantized.onnx';
  static const _modelBytes = 118308185;
  static const _modelSha =
      'f80102d3f2a1229f387d3c81909990d8945513e347b0eab049f7de3c6f98c193';
  static const _tokenizerFile = 'tokenizer.json';
  static const _tokenizerBytes = 17082730;
  static const _tokenizerSha =
      '0b44a9d7b51c3c62626640cda0e2c2f70fdacdc25bbbd68038369d14ebdf4c39';
  static const _totalBytes = _modelBytes + _tokenizerBytes;

  final progress = ValueNotifier(const SemanticProgress());
  final Future<Directory> Function() _directoryProvider;
  SentencePieceTokenizer? _tokenizer;
  OrtSession? _session;
  Future<void>? _enableFuture;
  Future<void> _searchTail = Future<void>.value();
  int _downloaded = 0;

  bool get isReady => _session != null && _tokenizer != null;

  Future<void> enable() {
    if (isReady) return Future<void>.value();
    final active = _enableFuture;
    if (active != null) return active;
    final future = _enable();
    _enableFuture = future;
    return future.whenComplete(() => _enableFuture = null);
  }

  Future<void> _enable() async {
    _downloaded = 0;
    progress.value = const SemanticProgress(phase: SemanticPhase.downloading);
    try {
      final directory = await _modelDirectory();
      await _ensureFile(
        directory,
        _modelFile,
        '$_repo/resolve/$_revision/onnx/$_modelFile',
        _modelBytes,
        _modelSha,
      );
      await _ensureFile(
        directory,
        _tokenizerFile,
        '$_repo/resolve/$_revision/$_tokenizerFile',
        _tokenizerBytes,
        _tokenizerSha,
      );
      progress.value = const SemanticProgress(
        phase: SemanticPhase.loading,
        fraction: 1,
      );
      _tokenizer = await TokenizerJsonLoader.fromJsonFile(
        p.join(directory.path, _tokenizerFile),
      );
      OrtEnv.instance.init();
      final options = OrtSessionOptions()..setIntraOpNumThreads(2);
      try {
        final model = File(p.join(directory.path, _modelFile));
        _session = Platform.isWindows
            ? OrtSession.fromBuffer(await model.readAsBytes(), options)
            : OrtSession.fromFile(model, options);
      } finally {
        options.release();
      }
      progress.value = const SemanticProgress(
        phase: SemanticPhase.ready,
        fraction: 1,
      );
    } on Object catch (error) {
      progress.value = SemanticProgress(
        phase: SemanticPhase.failed,
        error: error.toString(),
      );
      rethrow;
    }
  }

  Future<Directory> _modelDirectory() async {
    final support = await _directoryProvider();
    final directory = Directory(p.join(support.path, 'semantic-models'));
    await directory.create(recursive: true);
    return directory;
  }

  static Future<Directory> _defaultDirectory() =>
      getApplicationSupportDirectory();

  static Future<Directory> Function() _directoryAt(Directory directory) =>
      () async => directory;

  Future<void> _ensureFile(
    Directory directory,
    String name,
    String url,
    int expectedBytes,
    String expectedSha,
  ) async {
    final target = File(p.join(directory.path, name));
    if (await _isValid(target, expectedBytes, expectedSha)) {
      _downloaded += expectedBytes;
      _notifyDownload();
      return;
    }
    if (await target.exists()) await target.delete();
    final partial = File('${target.path}.part');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final request = await client.getUrl(Uri.parse(url));
      final response = await request.close().timeout(
        const Duration(minutes: 2),
      );
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Model download failed: HTTP ${response.statusCode}',
          uri: Uri.parse(url),
        );
      }
      final sink = partial.openWrite();
      try {
        await for (final chunk in response.timeout(
          const Duration(minutes: 5),
        )) {
          sink.add(chunk);
          _downloaded += chunk.length;
          _notifyDownload();
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (!await _isValid(partial, expectedBytes, expectedSha)) {
        throw const FormatException('Downloaded model file failed validation.');
      }
      await partial.rename(target.path);
    } catch (_) {
      if (await partial.exists()) await partial.delete();
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> _isValid(File file, int bytes, String expectedSha) async {
    if (!await file.exists() || await file.length() != bytes) return false;
    final actualSha = (await sha256.bind(file.openRead()).first).toString();
    return actualSha == expectedSha;
  }

  void _notifyDownload() {
    progress.value = SemanticProgress(
      phase: SemanticPhase.downloading,
      fraction: (_downloaded / _totalBytes).clamp(0, 1).toDouble(),
    );
  }

  Future<List<SemanticHit>> search(
    String query,
    List<Note> notes,
    Repository repo,
  ) {
    final result = Completer<List<SemanticHit>>();
    _searchTail = _searchTail.then((_) async {
      try {
        result.complete(await _search(query, notes, repo));
      } on Object catch (error, stackTrace) {
        result.completeError(error, stackTrace);
      }
    });
    return result.future;
  }

  Future<List<SemanticHit>> _search(
    String query,
    List<Note> notes,
    Repository repo,
  ) async {
    final session = _session;
    final tokenizer = _tokenizer;
    if (session == null || tokenizer == null) {
      throw StateError('Semantic search model is not enabled.');
    }
    final activeNotes = {for (final note in notes) note.id: note};
    final cached = repo.semanticVectors(modelId);
    repo.deleteSemanticVectors(
      cached.keys.where((id) => !activeNotes.containsKey(id)),
    );
    final vectors = <String, List<double>>{};
    var indexed = 0;
    progress.value = SemanticProgress(
      phase: SemanticPhase.indexing,
      indexed: 0,
      total: notes.length,
    );
    for (final note in notes) {
      final saved = cached[note.id];
      if (saved != null &&
          saved.$1 == note.updatedAt.millisecondsSinceEpoch &&
          saved.$2.length == 384) {
        vectors[note.id] = saved.$2;
      } else {
        final vector = await _embed(
          'passage: ${_passage(note)}',
          tokenizer,
          session,
        );
        vectors[note.id] = vector;
        repo.saveSemanticVector(note.id, modelId, note.updatedAt, vector);
      }
      indexed++;
      if (indexed == notes.length || indexed % 5 == 0) {
        progress.value = SemanticProgress(
          phase: SemanticPhase.indexing,
          indexed: indexed,
          total: notes.length,
        );
      }
    }
    final queryVector = await _embed(
      'query: ${query.trim()}',
      tokenizer,
      session,
    );
    final hits = [
      for (final note in notes)
        SemanticHit(note, _dot(queryVector, vectors[note.id]!)),
    ]..sort((a, b) => b.score.compareTo(a.score));
    progress.value = SemanticProgress(
      phase: SemanticPhase.ready,
      indexed: indexed,
      total: notes.length,
      fraction: 1,
    );
    return hits.take(40).toList();
  }

  String _passage(Note note) {
    final text = '${note.title}\n${note.keywords}\n${note.body}'.trim();
    return text.length > 1200 ? text.substring(0, 1200) : text;
  }

  Future<List<double>> _embed(
    String text,
    SentencePieceTokenizer tokenizer,
    OrtSession session,
  ) async {
    final encoding = tokenizer.encode(text);
    final ids = Int64List.fromList(encoding.ids.take(512).toList());
    final mask = Int64List.fromList(
      encoding.attentionMask.take(ids.length).toList(),
    );
    final inputs = <String, OrtValue>{};
    final options = OrtRunOptions();
    List<OrtValue?>? outputs;
    try {
      for (final name in session.inputNames) {
        switch (name) {
          case 'input_ids':
            inputs[name] = OrtValueTensor.createTensorWithDataList(ids, [
              1,
              ids.length,
            ]);
          case 'attention_mask':
            inputs[name] = OrtValueTensor.createTensorWithDataList(mask, [
              1,
              mask.length,
            ]);
          case 'token_type_ids':
            inputs[name] = OrtValueTensor.createTensorWithDataList(
              Int64List(ids.length),
              [1, ids.length],
            );
          default:
            throw StateError('Unexpected E5 model input: $name');
        }
      }
      outputs = await session.runAsync(options, inputs);
      if (outputs == null || outputs.isEmpty || outputs.first == null) {
        throw StateError('E5 model returned no embedding output.');
      }
      final hidden = outputs.first!.value as List;
      final tokens = hidden.first as List;
      final dimensions = (tokens.first as List).length;
      if (dimensions != 384) {
        throw StateError('Unexpected E5 embedding size: $dimensions.');
      }
      final vector = List<double>.filled(dimensions, 0);
      final attentionCount = mask.fold<int>(0, (sum, value) => sum + value);
      if (attentionCount == 0) {
        throw StateError('E5 tokenizer returned an empty attention mask.');
      }
      for (var i = 0; i < mask.length && i < tokens.length; i++) {
        if (mask[i] == 0) continue;
        final token = tokens[i] as List;
        for (var j = 0; j < dimensions; j++) {
          vector[j] += (token[j] as num).toDouble();
        }
      }
      for (var i = 0; i < dimensions; i++) {
        vector[i] /= attentionCount;
      }
      final norm = math.sqrt(
        vector.fold<double>(0, (sum, value) => sum + value * value),
      );
      if (norm == 0) throw StateError('E5 model returned a zero vector.');
      return [for (final value in vector) value / norm];
    } finally {
      for (final input in inputs.values) {
        input.release();
      }
      for (final output in outputs ?? const <OrtValue?>[]) {
        output?.release();
      }
      options.release();
    }
  }

  double _dot(List<double> a, List<double> b) {
    var score = 0.0;
    for (var i = 0; i < a.length; i++) {
      score += a[i] * b[i];
    }
    return score;
  }
}
