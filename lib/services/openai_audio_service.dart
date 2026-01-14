import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// ⚠️ Ne mets CETTE CLÉ que pour tes tests.
/// Ne publie pas l’app avec la clé en dur.
/// Idéalement, tu feras un backend (Cloud Functions).
const String openAIApiKey = 'YOUR_OPENAI_API_KEY_HERE';

class ParsedTask {
  final String titre;
  final String description;
  final DateTime? deadline;
  final String texteOriginal; // texte transcrit brut

  ParsedTask({
    required this.titre,
    required this.description,
    required this.deadline,
    required this.texteOriginal,
  });
}

class OpenAIAudioService {
  /// 1) Envoie l’audio à /v1/audio/transcriptions (gpt-4o-mini-transcribe)
  /// 2) Envoie le texte transcrit à /v1/chat/completions (gpt-4.1-mini)
  ///    pour obtenir un JSON (titre, description, deadline) en FR.
  static Future<ParsedTask> processAudioFile(String filePath) async {
    if (openAIApiKey == 'YOUR_OPENAI_API_KEY_HERE') {
      throw Exception(
          'Configure ta clé OpenAI dans openai_audio_service.dart');
    }

    // ------------------------
    // 1) Transcription audio
    // ------------------------
    final uriTranscription =
        Uri.parse('https://api.openai.com/v1/audio/transcriptions');

    final request = http.MultipartRequest('POST', uriTranscription)
      ..headers['Authorization'] = 'Bearer $openAIApiKey'
      ..files.add(await http.MultipartFile.fromPath('file', filePath))
      ..fields['model'] = 'gpt-4o-mini-transcribe'
      ..fields['response_format'] = 'json';

    final streamedResponse = await request.send();
    final responseBody = await streamedResponse.stream.bytesToString();

    if (streamedResponse.statusCode != 200) {
      throw Exception(
          'Erreur transcription (${streamedResponse.statusCode}): $responseBody');
    }

    final transData = jsonDecode(responseBody) as Map<String, dynamic>;
    // Pour gpt-4o-mini-transcribe / whisper-1 : champ "text"
    final transcribedText =
        (transData['text'] as String?)?.trim() ?? '';

    if (transcribedText.isEmpty) {
      throw Exception('Transcription vide');
    }

    // ------------------------
    // 2) Extraction de tâche en FR via Chat Completions
    // ------------------------
    final uriChat = Uri.parse('https://api.openai.com/v1/chat/completions');

    final chatResp = await http.post(
      uriChat,
      headers: {
        'Authorization': 'Bearer $openAIApiKey',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'model': 'gpt-4.1-mini',
        'response_format': {'type': 'json_object'},
        'messages': [
          {
            'role': 'system',
            'content': '''
Tu es un assistant pour un gestionnaire de tâches d'équipe.

On te donne une TRANSCRIPTION d'une note vocale en texte (dans n'importe quelle langue).
Ta mission :
1) Comprendre le sens global.
2) Exprimer le résultat en FRANÇAIS.
3) Renvoyer un JSON avec :
   - "titre": un titre très court en français (max ~60 caractères)
   - "description": une description claire en français (quelques phrases max)
   - "deadline": une date/heure au format ISO 8601 (ex: "2025-01-07T18:00:00")
                SI une date ou un délai précis est mentionné (ex: demain 10h,
                avant lundi, ce soir...), sinon null.

Réponds STRICTEMENT en JSON valide, sans texte autour.
          '''
          },
          {
            'role': 'user',
            'content': transcribedText,
          },
        ],
      }),
    );

    if (chatResp.statusCode != 200) {
      throw Exception(
          'Erreur Chat GPT (${chatResp.statusCode}): ${chatResp.body}');
    }

    final chatData = jsonDecode(chatResp.body) as Map<String, dynamic>;
    final content = chatData['choices'][0]['message']['content'];

    final jsonTask = jsonDecode(content) as Map<String, dynamic>;

    final titre = (jsonTask['titre'] as String?)?.trim() ?? 'Tâche sans titre';
    final description =
        (jsonTask['description'] as String?)?.trim() ?? '';
    final deadlineRaw = jsonTask['deadline'];

    DateTime? deadline;
    if (deadlineRaw != null && deadlineRaw is String && deadlineRaw.isNotEmpty) {
      try {
        deadline = DateTime.parse(deadlineRaw);
      } catch (_) {
        deadline = null;
      }
    }

    return ParsedTask(
      titre: titre,
      description: description,
      deadline: deadline,
      texteOriginal: transcribedText,
    );
  }
}
