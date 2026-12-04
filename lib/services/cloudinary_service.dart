import 'dart:io' show Platform;

/// Cloudinary service placeholder.
/// Replace with actual SDK integration when API keys are available.
class CloudinaryService {
  /// Cloud name – read from environment variable CLOUDINARY_CLOUD_NAME.
  static String get cloudName => Platform.environment['CLOUDINARY_CLOUD_NAME'] ?? 'demo';

  /// API key – read from environment variable CLOUDINARY_API_KEY.
  static String get apiKey => Platform.environment['CLOUDINARY_API_KEY'] ?? 'demo_key';

  /// API secret – read from environment variable CLOUDINARY_API_SECRET.
  static String get apiSecret => Platform.environment['CLOUDINARY_API_SECRET'] ?? 'demo_secret';

  /// Upload an image to Cloudinary.
  /// [path] is the local file path or network URL.
  /// Returns the secure URL of the uploaded asset.
  static Future<String> uploadImage(String path) async {
    // TODO: implement real upload using cloudinary_core or http multipart request.
    // For now return a placeholder URL that includes the cloud name.
    return 'https://res.cloudinary.com/$cloudName/image/upload/sample.jpg';
  }

  /// Generate a signed upload URL (placeholder).
  static Future<String> getSignedUploadURL() async {
    return 'https://api.cloudinary.com/v1_1/$cloudName/upload';
  }
}