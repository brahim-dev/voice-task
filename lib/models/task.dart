import 'package:cloud_firestore/cloud_firestore.dart';

/// Statuts possibles d'une tâche.
/// On stocke les valeurs en string dans Firestore.
class TaskStatus {
  static const String newTask = 'NEW';
  static const String processing = 'PROCESSING';
  static const String done = 'DONE';
  static const String accepted = 'ACCEPTED';
  static const String rejected = 'REJECTED';
}

/// Une entrée dans l'historique des statuts.
class StatusHistoryEntry {
  final String statut;      // ex: NEW, PROCESSING, DONE...
  final DateTime date;      // quand le statut a été appliqué
  final String uid;         // qui a changé le statut

  StatusHistoryEntry({
    required this.statut,
    required this.date,
    required this.uid,
  });

  Map<String, dynamic> toMap() {
    return {
      'statut': statut,
      'date': Timestamp.fromDate(date),
      'uid': uid,
    };
  }

  factory StatusHistoryEntry.fromMap(Map<String, dynamic> map) {
    return StatusHistoryEntry(
      statut: map['statut'] as String? ?? TaskStatus.newTask,
      date: (map['date'] as Timestamp).toDate(),
      uid: map['uid'] as String? ?? '',
    );
  }
}

/// Modèle principal d'une tâche.
class Task {
  final String id;
  final String planningId;

  final String titre;                // en français
  final String? description;         // texte explicatif en français
  final String? texteOriginal;       // texte brut dans la langue d'origine
  final String? langueOriginale;     // ex: "fr", "en", "ar"
  final String statut;               // voir TaskStatus
  final String createdBy;
  final String? assignedTo;
  final DateTime createdAt;
  final DateTime? updatedAt;

  final List<StatusHistoryEntry> historiqueStatuts;

  final String? noteRejet;           // note de rejet, en français
  final String? noteRejetOriginale;  // note de rejet texte original
  final String? noteRejetAudioUrl;

  Task({
    required this.id,
    required this.planningId,
    required this.titre,
    this.description,
    this.texteOriginal,
    this.langueOriginale,
    required this.statut,
    required this.createdBy,
    this.assignedTo,
    required this.createdAt,
    this.updatedAt,
    required this.historiqueStatuts,
    this.noteRejet,
    this.noteRejetOriginale,
    this.noteRejetAudioUrl, 
  });

  Map<String, dynamic> toMap() {
    return {
      'titre': titre,
      'description': description,
      'texteOriginal': texteOriginal,
      'langueOriginale': langueOriginale,
      'statut': statut,
      'createdBy': createdBy,
      'assignedTo': assignedTo,
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': updatedAt != null ? Timestamp.fromDate(updatedAt!) : null,
      'historiqueStatuts': historiqueStatuts.map((e) => e.toMap()).toList(),
      'noteRejet': noteRejet,
      'noteRejetOriginale': noteRejetOriginale,
    };
  }

  factory Task.fromDoc(
    String planningId,
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data()!;
    final histList = (data['historiqueStatuts'] as List<dynamic>?)
            ?.cast<Map<String, dynamic>>() ??
        [];

    return Task(
      id: doc.id,
      planningId: planningId,
      titre: data['titre'] as String? ?? '',
      description: data['description'] as String?,
      texteOriginal: data['texteOriginal'] as String?,
      langueOriginale: data['langueOriginale'] as String?,
      statut: data['statut'] as String? ?? TaskStatus.newTask,
      createdBy: data['createdBy'] as String? ?? '',
      assignedTo: data['assignedTo'] as String?,
      createdAt: (data['createdAt'] as Timestamp).toDate(),
      updatedAt: (data['updatedAt'] as Timestamp?)?.toDate(),
      historiqueStatuts:
          histList.map((m) => StatusHistoryEntry.fromMap(m)).toList(),
      noteRejet: data['noteRejet'] as String?,
      noteRejetOriginale: data['noteRejetOriginale'] as String?,
      noteRejetAudioUrl: data['noteRejetAudioUrl'] as String?,  // ⬅️ ajouté
    );
  }
}
