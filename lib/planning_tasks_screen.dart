import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart' as firebase_storage;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:record/record.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import 'services/openai_audio_service.dart';
import 'models/task.dart';

class PlanningTasksScreen extends StatelessWidget {
  final String planningId;
  final String planningName;
  final String adminUid;

  const PlanningTasksScreen({
    super.key,
    required this.planningId,
    required this.planningName,
    required this.adminUid,
  });

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser!.uid;
    final isAdmin = uid == adminUid;

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(planningName),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'En cours'),
              Tab(text: 'Historique'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            // En cours : nouveau, en cours, terminé, rejeté
            _TasksList(
              planningId: planningId,
              statusFilter: const [
                TaskStatus.newTask,
                TaskStatus.processing,
                TaskStatus.done,
                TaskStatus.rejected,
              ],
              isAdmin: isAdmin,
              adminUid: adminUid,
              showOnlyHistory: false,
            ),
            // Historique : accepté uniquement
            _TasksList(
              planningId: planningId,
              statusFilter: const [
                TaskStatus.accepted,
              ],
              isAdmin: isAdmin,
              adminUid: adminUid,
              showOnlyHistory: true,
            ),
          ],
        ),
        floatingActionButton: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isAdmin)
              FloatingActionButton.extended(
                heroTag: 'voice',
                onPressed: () =>
                    _showVoiceTaskCreator(context, planningId, adminUid),
                icon: const Icon(Icons.mic),
                label: const Text('Ajouter par voix'),
              ),
            const SizedBox(height: 12),
            if (isAdmin)
              FloatingActionButton.extended(
                heroTag: 'manual',
                onPressed: () =>
                    _showCreateTaskBottomSheet(context, planningId, adminUid),
                icon: const Icon(Icons.add),
                label: const Text('Nouvelle tâche'),
              ),
          ],
        ),
      ),
    );
  }
}

class _TasksList extends StatelessWidget {
  final String planningId;
  final List<String> statusFilter;
  final bool isAdmin;
  final String adminUid;
  final bool showOnlyHistory;

  const _TasksList({
    required this.planningId,
    required this.statusFilter,
    required this.isAdmin,
    required this.adminUid,
    required this.showOnlyHistory,
  });

  @override
  Widget build(BuildContext context) {
    final tasksQuery = FirebaseFirestore.instance
        .collection('plannings')
        .doc(planningId)
        .collection('tasks')
        .where('statut', whereIn: statusFilter)
        .orderBy('createdAt', descending: false);

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: tasksQuery.snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Text('Erreur : ${snapshot.error}'),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        final docs = snapshot.data?.docs ?? [];
        if (docs.isEmpty) {
          return Center(
            child: Text(
              showOnlyHistory
                  ? 'Aucune tâche dans l’historique.'
                  : 'Aucune tâche en cours.',
            ),
          );
        }

        return ListView.separated(
          itemCount: docs.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final snap = docs[index];
            final task = Task.fromDoc(planningId, snap);

            final deadline =
                (snap.data()['deadline'] as Timestamp?)?.toDate();
            final deadlineText = deadline != null
                ? '${deadline.day.toString().padLeft(2, '0')}/'
                    '${deadline.month.toString().padLeft(2, '0')}/'
                    '${deadline.year}  '
                    '${deadline.hour.toString().padLeft(2, '0')}:'
                    '${deadline.minute.toString().padLeft(2, '0')}'
                : 'Sans deadline';

            final statutLabel = _statusLabel(task.statut);
            final statutColor = _statusColor(task.statut);

            return ListTile(
              title: Text(task.titre),
              subtitle: Text(deadlineText),
              leading: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: statutColor.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  statutLabel,
                  style: TextStyle(
                    color: statutColor,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ),
              onTap: () => _showTaskDetailsBottomSheet(
                context: context,
                taskSnap: snap,
                task: task,
                isAdmin: isAdmin,
              ),
            );
          },
        );
      },
    );
  }
}

/// Helpers globaux pour les labels/couleurs de statuts
String _statusLabel(String statut) {
  switch (statut) {
    case TaskStatus.processing:
      return 'En cours';
    case TaskStatus.done:
      return 'Terminé';
    case TaskStatus.accepted:
      return 'Accepté';
    case TaskStatus.rejected:
      return 'Rejeté';
    case TaskStatus.newTask:
    default:
      return 'Nouveau';
  }
}

Color _statusColor(String statut) {
  switch (statut) {
    case TaskStatus.processing:
      return Colors.orange;
    case TaskStatus.done:
      return Colors.blueGrey;
    case TaskStatus.accepted:
      return Colors.green;
    case TaskStatus.rejected:
      return Colors.red;
    case TaskStatus.newTask:
    default:
      return Colors.indigo;
  }
}

/// --- DÉTAIL D’UNE TÂCHE + HISTORIQUE ---
void _showTaskDetailsBottomSheet({
  required BuildContext context,
  required DocumentSnapshot<Map<String, dynamic>> taskSnap,
  required Task task,
  required bool isAdmin,
}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        minChildSize: 0.4,
        maxChildSize: 0.95,
        builder: (context, scrollController) {
          return FutureBuilder<Map<String, String>>(
            future: _loadUserNamesForHistory(task),
            builder: (context, userSnap) {
              final userNames = userSnap.data ?? {};
              final history = List<StatusHistoryEntry>.from(
                task.historiqueStatuts,
              )..sort((a, b) => a.date.compareTo(b.date));

              String _userLabel(String uid) {
                if (userNames.containsKey(uid)) return userNames[uid]!;
                if (uid.isEmpty) return 'Utilisateur inconnu';
                return uid;
              }

              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: SingleChildScrollView(
                  controller: scrollController,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              task.titre,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color:
                                  _statusColor(task.statut).withOpacity(0.15),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              _labelForRadio(task.statut),
                              style: TextStyle(
                                color: _statusColor(task.statut),
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (task.description != null &&
                          task.description!.isNotEmpty) ...[
                        const Text(
                          'Description :',
                          style: TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 14),
                        ),
                        const SizedBox(height: 4),
                        Text(task.description!),
                        const SizedBox(height: 12),
                      ],
                      if (task.texteOriginal != null &&
                          task.texteOriginal!.isNotEmpty) ...[
                        const Text(
                          'Texte dicté (original) :',
                          style: TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 14),
                        ),
                        const SizedBox(height: 4),
                        Text(task.texteOriginal!),
                        const SizedBox(height: 12),
                      ],

                      // 🔊 Audio de rejet si disponible
                      if (task.noteRejetAudioUrl != null &&
                          task.noteRejetAudioUrl!.isNotEmpty) ...[
                        const Divider(),
                        const SizedBox(height: 8),
                        const Text(
                          'Raison du rejet (audio) :',
                          style: TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 14),
                        ),
                        const SizedBox(height: 8),
                        _AudioPlayerWidget(audioUrl: task.noteRejetAudioUrl!),
                        const SizedBox(height: 12),
                      ],

                      const Divider(),
                      const SizedBox(height: 8),
                      const Text(
                        'Historique des statuts :',
                        style: TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 14),
                      ),
                      const SizedBox(height: 8),
                      if (history.isEmpty)
                        const Text('Aucun historique disponible.'),
                      if (history.isNotEmpty)
                        Column(
                          children: history.map((entry) {
                            final date = entry.date;
                            final dateStr =
                                '${date.day.toString().padLeft(2, '0')}/'
                                '${date.month.toString().padLeft(2, '0')}/'
                                '${date.year} '
                                '${date.hour.toString().padLeft(2, '0')}:'
                                '${date.minute.toString().padLeft(2, '0')}';

                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                Icons.circle,
                                size: 12,
                                color: _statusColor(entry.statut),
                              ),
                              title: Text(_labelForRadio(entry.statut)),
                              subtitle: Text(
                                '$dateStr • ${_userLabel(entry.uid)}',
                              ),
                            );
                          }).toList(),
                        ),
                      const SizedBox(height: 16),
                      Align(
                        alignment: Alignment.centerRight,
                        child: ElevatedButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            _showChangeStatusDialog(
                              context: context,
                              taskSnap: taskSnap,
                              task: task,
                              isAdmin: isAdmin,
                            );
                          },
                          icon: const Icon(Icons.edit),
                          label: const Text('Modifier le statut'),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      );
    },
  );
}

Future<Map<String, String>> _loadUserNamesForHistory(Task task) async {
  final firestore = FirebaseFirestore.instance;
  final uids = <String>{};

  if (task.createdBy.isNotEmpty) {
    uids.add(task.createdBy);
  }
  for (final entry in task.historiqueStatuts) {
    if (entry.uid.isNotEmpty) {
      uids.add(entry.uid);
    }
  }

  final Map<String, String> result = {};

  for (final uid in uids) {
    try {
      final snap = await firestore.collection('users').doc(uid).get();
      if (snap.exists) {
        final data = snap.data() as Map<String, dynamic>;
        final name = (data['fullName'] as String?) ??
            (data['email'] as String?) ??
            uid;
        result[uid] = name;
      } else {
        result[uid] = uid;
      }
    } catch (_) {
      result[uid] = uid;
    }
  }

  return result;
}

/// --- DIALOGUE DE CHANGEMENT DE STATUT ---
void _showChangeStatusDialog({  
  required BuildContext context,
  required DocumentSnapshot<Map<String, dynamic>> taskSnap,
  required Task task,
  required bool isAdmin,
}) {
  String selectedStatus = task.statut;

  final userTransitions = <String>[
    TaskStatus.newTask,
    TaskStatus.processing,
    TaskStatus.done,
  ];

  final adminTransitions = <String>[
    TaskStatus.newTask,
    TaskStatus.processing,
    TaskStatus.done,
    TaskStatus.accepted,
    TaskStatus.rejected,
  ];

  final allowedStatuses = isAdmin ? adminTransitions : userTransitions;

  showDialog(
    context: context,
    builder: (ctx) {
      return AlertDialog(
        title: const Text('Modifier le statut'),
        content: StatefulBuilder(
          builder: (context, setState) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: allowedStatuses.map((status) {
                return RadioListTile<String>(
                  value: status,
                  groupValue: selectedStatus,
                  title: Text(_labelForRadio(status)),
                  onChanged: (value) {
                    setState(() {
                      selectedStatus = value!;
                    });
                  },
                );
              }).toList(),
            );
          },
        ),
        actions: [
          TextButton(
  onPressed: () async {
    // sécurité: user normal ne peut pas rejeter
    if (selectedStatus == TaskStatus.rejected && !isAdmin) {
      Navigator.pop(ctx);
      return;
    }

    // ✅ Admin reject => fermer le dialog, attendre un peu, puis ouvrir l'audio sheet
    if (selectedStatus == TaskStatus.rejected && isAdmin) {
      Navigator.pop(ctx); // ferme AlertDialog

      await Future.delayed(const Duration(milliseconds: 250));

      if (context.mounted) {
        _showRejectionVoiceDialog(context, taskSnap, task);
      }
      return;
    }

    // ✅ Tous les autres statuts => update Firestore
    await _updateTaskStatus(taskSnap, task, selectedStatus);

    if (ctx.mounted) Navigator.pop(ctx);
  },
  child: const Text('Enregistrer'),
),

        ],
      );
    },
  );
}

String _labelForRadio(String status) {
  switch (status) {
    case TaskStatus.processing:
      return 'En cours';
    case TaskStatus.done:
      return 'Terminé';
    case TaskStatus.accepted:
      return 'Accepté';
    case TaskStatus.rejected:
      return 'Rejeté';
    case TaskStatus.newTask:
    default:
      return 'Nouveau';
  }
}

Future<void> _updateTaskStatus(
  DocumentSnapshot<Map<String, dynamic>> taskSnap,
  Task task,
  String newStatus,
) async {
  final ref = taskSnap.reference;
  final uid = FirebaseAuth.instance.currentUser!.uid;
  final now = DateTime.now();

  final hist = List<Map<String, dynamic>>.from(
    (taskSnap.data()?['historiqueStatuts'] as List<dynamic>? ?? []),
  );

  hist.add(
    StatusHistoryEntry(
      statut: newStatus,
      date: now,
      uid: uid,
    ).toMap(),
  );

  await ref.update({
    'statut': newStatus,
    'updatedAt': Timestamp.fromDate(now),
    'historiqueStatuts': hist,
  });
}

/// --- REJET AVEC ENREGISTREMENT AUDIO ---
void _showRejectionVoiceDialog(
  BuildContext context,
  DocumentSnapshot<Map<String, dynamic>> taskSnap,
  Task task,
) {
  // Web: pas d'enregistrement
  if (kIsWeb) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Non disponible sur le web'),
        content: const Text(
          'L’enregistrement audio pour la raison du rejet est disponible uniquement sur mobile (Android / iOS).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return;
  }

  final recorder = AudioRecorder();

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (sheetCtx) {
      bool recording = false;
      bool saving = false;

      Future<void> startRecording(StateSetter setState) async {
        final ok = await recorder.hasPermission();
        if (!ok) {
          if (sheetCtx.mounted) {
            ScaffoldMessenger.of(sheetCtx).showSnackBar(
              const SnackBar(content: Text('Permission micro refusée.')),
            );
          }
          return;
        }

        final tempDir = await getTemporaryDirectory();
        final filePath =
            '${tempDir.path}/reject_${DateTime.now().millisecondsSinceEpoch}.m4a';

        setState(() => recording = true);

        await recorder.start(
          const RecordConfig(
            encoder: AudioEncoder.aacLc,
            bitRate: 128000,
            sampleRate: 44100,
          ),
          path: filePath,
        );
      }

      Future<void> stopRecording(StateSetter setState) async {
        setState(() => saving = true);

        final path = await recorder.stop();
        setState(() => recording = false);

        if (path == null) {
          setState(() => saving = false);
          if (sheetCtx.mounted) {
            ScaffoldMessenger.of(sheetCtx).showSnackBar(
              const SnackBar(content: Text('Aucun audio enregistré.')),
            );
          }
          return;
        }

        try {
          final url = await _uploadRejectionAudio(path, taskSnap.id);
          await _saveRejectedTaskWithAudio(taskSnap, task, url);

          if (sheetCtx.mounted) Navigator.pop(sheetCtx);
        } catch (e) {
          setState(() => saving = false);
          if (sheetCtx.mounted) {
            ScaffoldMessenger.of(sheetCtx).showSnackBar(
              SnackBar(content: Text('Erreur rejet: $e')),
            );
          }
        }
      }

      return Padding(
        padding: EdgeInsets.only(
          left: 18,
          right: 18,
          top: 18,
          bottom: MediaQuery.of(sheetCtx).viewInsets.bottom + 18,
        ),
        child: StatefulBuilder(
          builder: (context, setState) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Dicter la raison du rejet (audio)',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Appuie sur le micro pour démarrer, puis sur stop pour valider le rejet.',
                ),
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  onPressed: saving
                      ? null
                      : () => recording
                          ? stopRecording(setState)
                          : startRecording(setState),
                  icon: Icon(recording ? Icons.stop : Icons.mic),
                  label: Text(
                    saving
                        ? 'Sauvegarde...'
                        : (recording ? 'Arrêter & Enregistrer' : 'Démarrer'),
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  '⚠️ Mobile uniquement (Android/iOS).',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            );
          },
        ),
      );
    },
  );
}

Future<String> _uploadRejectionAudio(String filePath, String taskId) async {
  final uid = FirebaseAuth.instance.currentUser!.uid;
  final storageRef = firebase_storage.FirebaseStorage.instance
      .ref()
      .child('rejections')
      .child(uid)
      .child('$taskId-${DateTime.now().millisecondsSinceEpoch}.m4a');

  final file = File(filePath);
  await storageRef.putFile(file);
  final url = await storageRef.getDownloadURL();
  return url;
}

Future<void> _saveRejectedTaskWithAudio(
  DocumentSnapshot<Map<String, dynamic>> taskSnap,
  Task task,
  String audioUrl,
) async {
  final ref = taskSnap.reference;
  final uid = FirebaseAuth.instance.currentUser!.uid;
  final now = DateTime.now();

  final hist = List<Map<String, dynamic>>.from(
    (taskSnap.data()?['historiqueStatuts'] as List<dynamic>? ?? []),
  );

  hist.add(
    StatusHistoryEntry(
      statut: TaskStatus.rejected,
      date: now,
      uid: uid,
    ).toMap(),
  );

  await ref.update({
    'statut': TaskStatus.rejected,
    'updatedAt': Timestamp.fromDate(now),
    'historiqueStatuts': hist,
    'noteRejetAudioUrl': audioUrl,
    'noteRejet': null,
    'noteRejetOriginale': null,
  });
}

/// --- WIDGET LECTEUR AUDIO ---
class _AudioPlayerWidget extends StatefulWidget {
  final String audioUrl;

  const _AudioPlayerWidget({required this.audioUrl});

  @override
  State<_AudioPlayerWidget> createState() => _AudioPlayerWidgetState();
}

class _AudioPlayerWidgetState extends State<_AudioPlayerWidget> {
  final AudioPlayer _player = AudioPlayer();
  bool _playing = false;

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _togglePlay() async {
    if (_playing) {
      await _player.stop();
      setState(() {
        _playing = false;
      });
    } else {
      await _player.play(UrlSource(widget.audioUrl));
      setState(() {
        _playing = true;
      });
      _player.onPlayerComplete.listen((event) {
        if (mounted) {
          setState(() {
            _playing = false;
          });
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ElevatedButton.icon(
      onPressed: _togglePlay,
      icon: Icon(_playing ? Icons.stop : Icons.play_arrow),
      label: Text(_playing ? 'Arrêter' : 'Écouter'),
    );
  }
}

/// --- PLACEHOLDERS POUR LA CRÉATION DE TÂCHES ---
void _showCreateTaskBottomSheet(
  BuildContext context,
  String planningId,
  String adminUid,
) {
  final titreCtrl = TextEditingController();
  final descCtrl = TextEditingController();
  DateTime? selectedDeadline;
  bool saving = false;

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      return Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
        ),
        child: StatefulBuilder(
          builder: (context, setState) {
            Future<void> pickDeadline() async {
              final now = DateTime.now();
              final date = await showDatePicker(
                context: ctx,
                initialDate: now,
                firstDate: now,
                lastDate: DateTime(now.year + 5),
              );
              if (date == null) return;

              final time = await showTimePicker(
                context: ctx,
                initialTime: TimeOfDay.now(),
              );
              if (time == null) return;

              setState(() {
                selectedDeadline = DateTime(
                  date.year,
                  date.month,
                  date.day,
                  time.hour,
                  time.minute,
                );
              });
            }

            Future<void> saveTask() async {
              if (titreCtrl.text.trim().isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content:
                        Text('Merci de saisir au moins un titre de tâche.'),
                  ),
                );
                return;
              }

              setState(() => saving = true);

              try {
                final uid = FirebaseAuth.instance.currentUser!.uid;
                final now = DateTime.now();

                final historique = [
                  StatusHistoryEntry(
                    statut: TaskStatus.newTask,
                    date: now,
                    uid: uid,
                  ).toMap(),
                ];

                await FirebaseFirestore.instance
                    .collection('plannings')
                    .doc(planningId)
                    .collection('tasks')
                    .add({
                  'titre': titreCtrl.text.trim(),
                  'description': descCtrl.text.trim().isEmpty
                      ? null
                      : descCtrl.text.trim(),
                  'statut': TaskStatus.newTask,
                  'createdAt': Timestamp.fromDate(now),
                  'updatedAt': Timestamp.fromDate(now),
                  'deadline': selectedDeadline != null
                      ? Timestamp.fromDate(selectedDeadline!)
                      : null,
                  'createdBy': uid,
                  'texteOriginal': null,
                  'noteRejet': null,
                  'noteRejetOriginale': null,
                  'noteRejetAudioUrl': null,
                  'historiqueStatuts': historique,
                });

                if (ctx.mounted) Navigator.pop(ctx);
              } catch (e) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Erreur lors de la création : $e'),
                  ),
                );
              } finally {
                if (ctx.mounted) setState(() => saving = false);
              }
            }

            final deadlineText = selectedDeadline == null
                ? 'Aucune deadline'
                : '${selectedDeadline!.day.toString().padLeft(2, '0')}/'
                    '${selectedDeadline!.month.toString().padLeft(2, '0')}/'
                    '${selectedDeadline!.year} '
                    '${selectedDeadline!.hour.toString().padLeft(2, '0')}:'
                    '${selectedDeadline!.minute.toString().padLeft(2, '0')}';

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Nouvelle tâche',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: titreCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Titre de la tâche',
                    hintText: 'Ex : Appeler le client X',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Description (optionnel)',
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Deadline : $deadlineText',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: pickDeadline,
                      icon: const Icon(Icons.calendar_today, size: 18),
                      label: const Text('Choisir'),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: saving ? null : () => Navigator.pop(ctx),
                      child: const Text('Annuler'),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: saving ? null : saveTask,
                      child: saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Enregistrer'),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      );
    },
  );
}

void _showVoiceTaskCreator(
  BuildContext context,
  String planningId,
  String adminUid,
) {
  // Sur le web, pas d'enregistrement audio : on bloque proprement
  if (kIsWeb) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Non disponible sur le web'),
        content: const Text(
          'L’ajout par audio fonctionne sur mobile (Android / iOS). '
          'Sur le web, utilise pour l’instant la création manuelle.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return;
  }

  final recorder = AudioRecorder();
  bool recording = false;
  bool loading = false;
  ParsedTask? parsed;
  String? audioPath;

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      Future<void> startRecording() async {
        if (!await recorder.hasPermission()) {
          ScaffoldMessenger.of(ctx).showSnackBar(
            const SnackBar(
              content: Text('Permission micro refusée.'),
            ),
          );
          return;
        }

        final tempDir = await getTemporaryDirectory();
        final path =
            '${tempDir.path}/voice_task_${DateTime.now().millisecondsSinceEpoch}.m4a';

        recording = true;

        await recorder.start(
          const RecordConfig(
            encoder: AudioEncoder.aacLc,
            bitRate: 128000,
            sampleRate: 44100,
          ),
          path: path,
        );

        audioPath = path;
        (ctx as Element).markNeedsBuild();
      }

      Future<void> stopRecordingAndSendToGPT() async {
        final path = await recorder.stop();
        recording = false;
        (ctx as Element).markNeedsBuild();

        if (path == null) {
          return;
        }
        audioPath = path;

        // Appel GPT : transcription + extraction
        try {
          loading = true;
          (ctx as Element).markNeedsBuild();

          parsed = await OpenAIAudioService.processAudioFile(path);

          loading = false;
          (ctx as Element).markNeedsBuild();
        } catch (e) {
          loading = false;
          (ctx as Element).markNeedsBuild();
          ScaffoldMessenger.of(ctx).showSnackBar(
            SnackBar(content: Text('Erreur OpenAI : $e')),
          );
        }
      }

      Future<void> saveTaskFromParsed() async {
        if (parsed == null) return;

        try {
          final uid = FirebaseAuth.instance.currentUser!.uid;
          final now = DateTime.now();

          final historique = [
            StatusHistoryEntry(
              statut: TaskStatus.newTask,
              date: now,
              uid: uid,
            ).toMap(),
          ];

          await FirebaseFirestore.instance
              .collection('plannings')
              .doc(planningId)
              .collection('tasks')
              .add({
            'titre': parsed!.titre,
            'description': parsed!.description.isEmpty
                ? null
                : parsed!.description,
            'statut': TaskStatus.newTask,
            'createdAt': Timestamp.fromDate(now),
            'updatedAt': Timestamp.fromDate(now),
            'deadline': parsed!.deadline != null
                ? Timestamp.fromDate(parsed!.deadline!)
                : null,
            'createdBy': uid,
            'texteOriginal': parsed!.texteOriginal, // texte transcrit
            'noteRejet': null,
            'noteRejetOriginale': null,
            'noteRejetAudioUrl': null,
            'historiqueStatuts': historique,
          });

          if (ctx.mounted) Navigator.pop(ctx);
        } catch (e) {
          ScaffoldMessenger.of(ctx).showSnackBar(
            SnackBar(content: Text('Erreur Firestore : $e')),
          );
        }
      }

      return Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
        ),
        child: StatefulBuilder(
          builder: (context, setState) {
            // petits helpers pour déclencher setState proprement
            Future<void> _start() async {
              await startRecording();
              setState(() {});
            }

            Future<void> _stopAndSend() async {
              await stopRecordingAndSendToGPT();
              setState(() {});
            }

            Future<void> _save() async {
              await saveTaskFromParsed();
              if (ctx.mounted) setState(() {});
            }

            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Ajouter une tâche par audio (GPT)',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    '1. Appuie sur le micro et dicte la tâche dans n’importe quelle langue.\n'
                    '2. GPT va transcrire, corriger et créer une tâche en français.\n'
                    '3. Tu peux modifier le texte avant d’enregistrer.',
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: ElevatedButton.icon(
                      onPressed: loading
                          ? null
                          : (recording ? _stopAndSend : _start),
                      icon: Icon(
                        recording ? Icons.stop : Icons.mic,
                      ),
                      label: Text(
                        recording
                            ? 'Arrêter et envoyer à GPT'
                            : 'Commencer l’enregistrement',
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (loading)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(8.0),
                        child: CircularProgressIndicator(),
                      ),
                    ),
                  const SizedBox(height: 12),
                  if (parsed != null) ...[
                    const Divider(),
                    const SizedBox(height: 8),
                    const Text(
                      'Résultat proposé (modifiable) :',
                      style: TextStyle(
                          fontWeight: FontWeight.w600, fontSize: 14),
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      initialValue: parsed!.titre,
                      decoration: const InputDecoration(
                        labelText: 'Titre',
                      ),
                      onChanged: (v) {
                        parsed = ParsedTask(
                          titre: v,
                          description: parsed!.description,
                          deadline: parsed!.deadline,
                          texteOriginal: parsed!.texteOriginal,
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      initialValue: parsed!.description,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Description',
                      ),
                      onChanged: (v) {
                        parsed = ParsedTask(
                          titre: parsed!.titre,
                          description: v,
                          deadline: parsed!.deadline,
                          texteOriginal: parsed!.texteOriginal,
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Deadline détectée : '
                      '${parsed!.deadline != null ? parsed!.deadline!.toLocal().toString() : 'Aucune'}',
                      style: const TextStyle(fontSize: 13),
                    ),
                    const SizedBox(height: 16),
                    Align(
                      alignment: Alignment.centerRight,
                      child: ElevatedButton.icon(
                        onPressed: _save,
                        icon: const Icon(Icons.save),
                        label: const Text('Enregistrer la tâche'),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      );
    },
  );
}
