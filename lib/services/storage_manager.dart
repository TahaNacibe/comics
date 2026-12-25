import 'package:luna_comics/helpers/resposne_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Reads a string value from shared preferences by key.
Future<ResponseBlock> readFromStorage(String key) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString(key);
    return ResponseBlock(
      success: true,
      message: "LOADED DATA FROM STORAGE",
      paylaod: data,
    );
  } catch (e) {
    return ResponseBlock(
      success: false,
      error: "UNKOWEN ERROR ACCURED AND CAN'T RECOVER",
      paylaod: e,
    );
  }
}

/// Saves a string value to shared preferences under the supplied key.
Future<ResponseBlock> saveToStorage(String key, String value) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, value);
    return ResponseBlock(success: true, message: "DATA SAVED INTO STORAGE");
  } catch (e) {
    return ResponseBlock(
      success: false,
      error: "UNKOWEN ERROR ACCURED AND CAN'T RECOVER",
      paylaod: e,
    );
  }
}
