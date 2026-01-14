import 'dart:convert';
import 'package:http/http.dart' as http;

/// Représente le résultat renvoyé par ton backend
class ParsedTask {
  final String titreFr;
  final String? descriptionFr;
  final String statut;      // normalement "NEW"
  final DateTime? deadline;
  final String texteOriginal;
  final String? langueOriginale;

  ParsedTask({
    required this.titreFr,
    this.descriptionFr,
    required this.statut,
    required this.deadline,
    required this.texteOriginal,
    this.langueOriginale,
  });

  factory ParsedTask.fromJson(Map<String, dynamic> json) {
    return ParsedTask(
      titreFr: json['titre_fr'] as String,
      descriptionFr: json['description_fr'] as String?,
      statut: json['statut'] as String? ?? 'NEW',
      deadline: json['deadline'] != null
          ? DateTime.parse(json['deadline'] as String)
          : null,
      texteOriginal: json['texte_original'] as String? ?? '',
      langueOriginale: json['langue_originale'] as String?,
    );
  }
}

class GptTaskService {
  final String baseUrl;

  GptTaskService({required this.baseUrl});

  /// Appelle ton endpoint backend pour analyser une phrase vocale
  Future<ParsedTask> parseTaskFromText(String text) async {
    final url = Uri.parse('$baseUrl/parse-task');

    final response = await http.post(
      url,
      headers: const {
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'text': text,
      }),
    );

    if (response.statusCode != 200) {
      throw Exception('Erreur backend GPT: ${response.statusCode}');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return ParsedTask.fromJson(data);
  }

  /// Optionnel: endpoint séparé pour formater / traduire la note de rejet
  Future<String> formatRejectionNote(String text) async {
    final url = Uri.parse('$baseUrl/parse-rejection');

    final response = await http.post(
      url,
      headers: const {
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'text': text,
      }),
    );

    if (response.statusCode != 200) {
      throw Exception('Erreur backend GPT: ${response.statusCode}');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return data['note_fr'] as String;
  }
}
