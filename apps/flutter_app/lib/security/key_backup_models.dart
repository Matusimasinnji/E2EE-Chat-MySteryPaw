class KeyBackupKdf {
  const KeyBackupKdf({
    required this.name,
    required this.iterations,
    required this.salt,
  });

  factory KeyBackupKdf.fromJson(Map<String, dynamic> json) {
    return KeyBackupKdf(
      name: json['name'].toString(),
      iterations: int.tryParse(json['iterations'].toString()) ?? 0,
      salt: json['salt'].toString(),
    );
  }

  final String name;
  final int iterations;
  final String salt;

  Map<String, Object> toJson() => {
        'name': name,
        'iterations': iterations,
        'salt': salt,
      };
}

class KeyBackupCipher {
  const KeyBackupCipher({
    required this.name,
    required this.nonce,
  });

  factory KeyBackupCipher.fromJson(Map<String, dynamic> json) {
    return KeyBackupCipher(
      name: json['name'].toString(),
      nonce: json['nonce'].toString(),
    );
  }

  final String name;
  final String nonce;

  Map<String, Object> toJson() => {
        'name': name,
        'nonce': nonce,
      };
}

class EncryptedKeyBackup {
  const EncryptedKeyBackup({
    required this.version,
    required this.app,
    required this.kdf,
    required this.cipher,
    required this.ciphertext,
    required this.createdAt,
    required this.publicFingerprint,
  });

  factory EncryptedKeyBackup.fromJson(Map<String, dynamic> json) {
    final kdf = json['kdf'];
    final cipher = json['cipher'];
    if (kdf is! Map<String, dynamic> || cipher is! Map<String, dynamic>) {
      throw const KeyBackupFormatException();
    }
    return EncryptedKeyBackup(
      version: json['version'].toString(),
      app: json['app'].toString(),
      kdf: KeyBackupKdf.fromJson(kdf),
      cipher: KeyBackupCipher.fromJson(cipher),
      ciphertext: json['ciphertext'].toString(),
      createdAt: int.tryParse(json['createdAt'].toString()) ?? 0,
      publicFingerprint: json['publicFingerprint'].toString(),
    );
  }

  final String version;
  final String app;
  final KeyBackupKdf kdf;
  final KeyBackupCipher cipher;
  final String ciphertext;
  final int createdAt;
  final String publicFingerprint;

  Map<String, Object> toJson() => {
        'version': version,
        'app': app,
        'kdf': kdf.toJson(),
        'cipher': cipher.toJson(),
        'ciphertext': ciphertext,
        'createdAt': createdAt,
        'publicFingerprint': publicFingerprint,
      };
}

class KeyBackupExport {
  const KeyBackupExport({
    required this.fileName,
    required this.jsonText,
    required this.publicFingerprint,
  });

  final String fileName;
  final String jsonText;
  final String publicFingerprint;
}

class KeyBackupImportResult {
  const KeyBackupImportResult({
    required this.publicFingerprint,
  });

  final String publicFingerprint;
}

class KeyBackupFormatException implements Exception {
  const KeyBackupFormatException();
}

class KeyBackupPasswordException implements Exception {
  const KeyBackupPasswordException();
}

class KeyBackupOverwriteRequiredException implements Exception {
  const KeyBackupOverwriteRequiredException();
}
