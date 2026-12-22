import 'dart:convert';
import 'dart:typed_data';

class ProtoException implements Exception {
  ProtoException(this.message);
  final String message;

  @override
  String toString() => 'ProtoException: $message';
}

class ProtoField {
  const ProtoField(this.fieldNumber, this.wireType, this.value);
  final int fieldNumber;
  final int wireType;
  final Object value; // int for wire 0, Uint8List for wire 1/2/5
}

(int, int) readVarint(Uint8List buf, int start) {
  var result = 0;
  var shift = 0;
  var i = start;
  final n = buf.length;
  while (true) {
    if (i >= n || shift > 63) {
      throw ProtoException('Truncated or overflowing varint');
    }
    final b = buf[i++];
    result |= (b & 0x7F) << shift;
    if (b < 0x80) return (result, i);
    shift += 7;
  }
}

List<ProtoField> parseFields(Uint8List buf) {
  var i = 0;
  final n = buf.length;
  final out = <ProtoField>[];
  while (i < n) {
    final (key, nextI) = readVarint(buf, i);
    i = nextI;
    final field = key >> 3;
    final wire = key & 7;
    if (field == 0) {
      throw ProtoException('Invalid field number 0');
    }
    switch (wire) {
      case 0:
        final (val, afterVal) = readVarint(buf, i);
        i = afterVal;
        out.add(ProtoField(field, wire, val));
      case 1:
        if (i + 8 > n) throw ProtoException('Truncated 64-bit field');
        out.add(ProtoField(field, wire, Uint8List.sublistView(buf, i, i + 8)));
        i += 8;
      case 2:
        final (len, afterLen) = readVarint(buf, i);
        i = afterLen;
        if (len < 0 || i + len > n) {
          throw ProtoException('Truncated length-delimited field');
        }
        out.add(ProtoField(field, wire, Uint8List.sublistView(buf, i, i + len)));
        i += len;
      case 5:
        if (i + 4 > n) throw ProtoException('Truncated 32-bit field');
        out.add(ProtoField(field, wire, Uint8List.sublistView(buf, i, i + 4)));
        i += 4;
      default:
        throw ProtoException('Unsupported wire type $wire');
    }
  }
  return out;
}

class ProtoUsage {
  const ProtoUsage({
    required this.input,
    required this.output,
    required this.cacheRead,
    required this.visibleOutput,
    required this.thinking,
  });

  final int input;
  final int output;
  final int cacheRead;
  final int visibleOutput;
  final int thinking;

  (int, int, int) get triple => (input, output, cacheRead);
}

ProtoUsage? _extractUsage(Uint8List blob) {
  final List<ProtoField> sub;
  try {
    sub = parseFields(blob);
  } on ProtoException {
    return null;
  }
  final ints = <int, int>{};
  for (final f in sub) {
    if (f.wireType == 0) {
      ints[f.fieldNumber] = f.value as int;
    }
  }
  if (ints.isEmpty) return null;
  return ProtoUsage(
    input: ints[2] ?? 0,
    output: ints[3] ?? 0,
    cacheRead: ints[5] ?? 0,
    visibleOutput: ints[9] ?? 0,
    thinking: ints[10] ?? 0,
  );
}

/// Decode Antigravity `steps.metadata` blob -> (timestampSeconds, ProtoUsage).
(double?, ProtoUsage?) decodeStepMeta(Uint8List? blob) {
  if (blob == null || blob.isEmpty) return (null, null);
  final List<ProtoField> top;
  try {
    top = parseFields(blob);
  } on ProtoException {
    return (null, null);
  }

  double? ts;
  ProtoUsage? usage;

  for (final f in top) {
    if (f.fieldNumber == 1 && f.wireType == 2 && ts == null) {
      try {
        final tfields = <int, int>{};
        for (final tf in parseFields(f.value as Uint8List)) {
          if (tf.wireType == 0) tfields[tf.fieldNumber] = tf.value as int;
        }
        final secs = tfields[1];
        final nanos = tfields[2] ?? 0;
        if (secs != null && secs > 0) {
          ts = secs.toDouble() + nanos.toDouble() / 1e9;
        }
      } on ProtoException {
        // Ignore malformed timestamp
      }
    } else if (f.fieldNumber == 9 && f.wireType == 2) {
      final parsed = _extractUsage(f.value as Uint8List);
      if (parsed != null) usage = parsed;
    }
  }
  return (ts, usage);
}

/// Decode Antigravity `gen_metadata.data` blob -> ((input, output, cacheRead), displayName, modelId).
((int, int, int)?, String?, String?) decodeGenMeta(Uint8List? blob) {
  if (blob == null || blob.isEmpty) return (null, null, null);
  final List<ProtoField> top;
  try {
    top = parseFields(blob);
  } on ProtoException {
    return (null, null, null);
  }

  Uint8List? innerBytes;
  for (final f in top) {
    if (f.fieldNumber == 1 && f.wireType == 2) {
      innerBytes = f.value as Uint8List;
      break;
    }
  }
  if (innerBytes == null || innerBytes.isEmpty) return (null, null, null);

  final List<ProtoField> inner;
  try {
    inner = parseFields(innerBytes);
  } on ProtoException {
    return (null, null, null);
  }

  (int, int, int)? usageTriple;
  (int, int, int)? fallbackTriple;
  String? modelId;
  String? displayName;

  for (final f in inner) {
    if (f.fieldNumber == 4 && f.wireType == 2) {
      final u = _extractUsage(f.value as Uint8List);
      if (u != null) usageTriple = u.triple;
    } else if (f.fieldNumber == 17 && f.wireType == 2 && fallbackTriple == null) {
      try {
        for (final sf in parseFields(f.value as Uint8List)) {
          if (sf.fieldNumber == 2 && sf.wireType == 2) {
            final u = _extractUsage(sf.value as Uint8List);
            if (u != null) {
              fallbackTriple = u.triple;
              break;
            }
          }
        }
      } on ProtoException {
        // Ignore
      }
    } else if (f.fieldNumber == 19 && f.wireType == 2) {
      final s = utf8.decode(f.value as Uint8List, allowMalformed: true).trim();
      if (s.isNotEmpty) modelId = s;
    } else if (f.fieldNumber == 21 && f.wireType == 2) {
      final s = utf8.decode(f.value as Uint8List, allowMalformed: true).trim();
      if (s.isNotEmpty) displayName = s;
    }
  }

  return (usageTriple ?? fallbackTriple, displayName, modelId);
}

String decodeRawSummaryTitle(Uint8List? blob) {
  if (blob == null || blob.isEmpty) return '';
  try {
    for (final f in parseFields(blob)) {
      if (f.fieldNumber == 1 && f.wireType == 2) {
        return utf8.decode(f.value as Uint8List, allowMalformed: true).trim();
      }
    }
  } on ProtoException {
    return '';
  }
  return '';
}
