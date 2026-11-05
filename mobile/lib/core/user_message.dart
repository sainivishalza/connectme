/// An error whose [message] is already written for the person using the app,
/// so a screen can show it as it is instead of a generic "Something went wrong".
abstract interface class UserMessage implements Exception {
  String get message;
}
