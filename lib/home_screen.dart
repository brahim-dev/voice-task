import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'planning_tasks_screen.dart';
import 'user_management_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser!;
    final uid = user.uid;

    final userDocRef =
        FirebaseFirestore.instance.collection('users').doc(uid);

    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: userDocRef.get(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Text(
                'Erreur chargement profil : ${snapshot.error}',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }

        final data = snapshot.data?.data();

        // Si pas de doc user → on considère pending
        final status = (data?['status'] as String?) ?? 'pending';
        final isGlobalAdmin = (data?['isAdmin'] as bool?) ?? false;
        final fullName = (data?['fullName'] as String?) ?? user.email ?? '';

        // Si le compte n’est pas actif → écran "en attente"
        if (status != 'active') {
          return Scaffold(
            appBar: AppBar(
              title: const Text('Compte en attente'),
              actions: [
                IconButton(
                  tooltip: 'Déconnexion',
                  icon: const Icon(Icons.logout),
                  onPressed: () => FirebaseAuth.instance.signOut(),
                ),
              ],
            ),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Text(
                  status == 'pending'
                      ? 'Bonjour $fullName 👋\n\nVotre compte est en attente de validation par l’administrateur.\nMerci de patienter, vous recevrez l’accès une fois validé.'
                      : 'Votre compte n’est pas autorisé à utiliser cette application.\nVeuillez contacter l’administrateur.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          );
        }

        // L’utilisateur est actif → on affiche la page des plannings
        final planningsQuery = FirebaseFirestore.instance
            .collection('plannings')
            .where('membres', arrayContains: uid);
            // .orderBy('creeLe', descending: true); // à remettre si index créé

        return Scaffold(
          appBar: AppBar(
            title: const Text('Mes plannings'),
            actions: [
              if (isGlobalAdmin)
                IconButton(
                  tooltip: 'Gérer les utilisateurs',
                  icon: const Icon(Icons.manage_accounts),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const UserManagementScreen(),
                      ),
                    );
                  },
                ),
              if (isGlobalAdmin)
                IconButton(
                  tooltip: 'Créer un planning',
                  icon: const Icon(Icons.add),
                  onPressed: () => _showCreatePlanningDialog(context),
                ),
              IconButton(
                tooltip: 'Rejoindre avec un code',
                icon: const Icon(Icons.group_add),
                onPressed: () => _showJoinPlanningDialog(context),
              ),
              IconButton(
                tooltip: 'Déconnexion',
                icon: const Icon(Icons.logout),
                onPressed: () => FirebaseAuth.instance.signOut(),
              ),
            ],
          ),
          body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: planningsQuery.snapshots(),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: Text(
                    'Erreur Firestore :\n${snapshot.error}',
                    textAlign: TextAlign.center,
                  ),
                );
              }

              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }

              final docs = snapshot.data?.docs ?? [];

              if (docs.isEmpty) {
                return const Center(
                  child: Text(
                    'Aucun planning pour le moment.\n\nDemandez à votre administrateur de vous ajouter,\nou rejoignez un planning avec un code.',
                    textAlign: TextAlign.center,
                  ),
                );
              }

              return ListView.separated(
                itemCount: docs.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final doc = docs[index];
                  final data = doc.data();
                  final nom =
                      data['nom'] as String? ?? 'Planning sans nom';
                  final code = data['codeInvitation'] as String? ?? '';
                  final adminUid = data['adminUid'] as String? ?? '';
                  final isPlanningAdmin = adminUid == uid;

                  return ListTile(
                    title: Text(nom),
                    subtitle: Text(
                      isPlanningAdmin
                          ? 'Code d’invitation : $code'
                          : 'Membre du planning',
                    ),
                    leading: Icon(
                      Icons.calendar_month,
                      color: isPlanningAdmin ? Colors.indigo : null,
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isPlanningAdmin)
                          PopupMenuButton<String>(
                            tooltip: 'Options du planning',
                            onSelected: (value) async {
                              if (value == 'code') {
                                _showInviteCodeDialog(
                                  context,
                                  planningName: nom,
                                  inviteCode: code,
                                );
                              } else if (value == 'delete') {
                                _showDeletePlanningDialog(
                                  context,
                                  planningId: doc.id,
                                  planningName: nom,
                                );
                              }
                            },
                            itemBuilder: (_) => [
                              const PopupMenuItem(
                                value: 'code',
                                child: Row(
                                  children: [
                                    Icon(Icons.key, size: 18),
                                    SizedBox(width: 8),
                                    Text('Voir / copier le code'),
                                  ],
                                ),
                              ),
                              const PopupMenuItem(
                                value: 'delete',
                                child: Row(
                                  children: [
                                    Icon(Icons.delete,
                                        color: Colors.red, size: 18),
                                    SizedBox(width: 8),
                                    Text(
                                      'Supprimer le planning',
                                      style: TextStyle(color: Colors.red),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PlanningTasksScreen(
                            planningId: doc.id,
                            planningName: nom,
                            adminUid: adminUid,
                          ),
                        ),
                      );
                    },
                  );
                },
              );
            },
          ),
        );
      },
    );
  }
}

void _showInviteCodeDialog(
  BuildContext context, {
  required String planningName,
  required String inviteCode,
}) {
  showDialog(
    context: context,
    builder: (ctx) {
      return AlertDialog(
        title: Text('Code pour "$planningName"'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SelectableText(
              inviteCode,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                letterSpacing: 2,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Partagez ce code avec les membres pour qu’ils rejoignent ce planning.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: inviteCode));
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Code copié dans le presse-papiers'),
                ),
              );
            },
            child: const Text('Copier le code'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Fermer'),
          ),
        ],
      );
    },
  );
}

void _showCreatePlanningDialog(BuildContext context) {
  final nomCtrl = TextEditingController();

  showDialog(
    context: context,
    builder: (ctx) {
      return AlertDialog(
        title: const Text('Créer un planning'),
        content: TextField(
          controller: nomCtrl,
          decoration: const InputDecoration(
            labelText: 'Nom du planning',
            hintText: 'Ex: Planning équipe commerciale',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () async {
              final nom = nomCtrl.text.trim();
              if (nom.isEmpty) return;

              final uid = FirebaseAuth.instance.currentUser!.uid;
              final code = _generateInviteCode();

              await FirebaseFirestore.instance.collection('plannings').add({
                'nom': nom,
                'codeInvitation': code,
                'adminUid': uid,
                'membres': [uid],
                'creeLe': FieldValue.serverTimestamp(),
              });

              Navigator.pop(ctx);
            },
            child: const Text('Créer'),
          ),
        ],
      );
    },
  );
}

void _showJoinPlanningDialog(BuildContext context) {
  final codeCtrl = TextEditingController();

  showDialog(
    context: context,
    builder: (ctx) {
      return AlertDialog(
        title: const Text('Rejoindre un planning'),
        content: TextField(
          controller: codeCtrl,
          decoration: const InputDecoration(
            labelText: 'Code d’invitation',
            hintText: 'Ex: AB12CD',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () async {
              final code = codeCtrl.text.trim().toUpperCase();
              if (code.isEmpty) return;

              final uid = FirebaseAuth.instance.currentUser!.uid;

              final snap = await FirebaseFirestore.instance
                  .collection('plannings')
                  .where('codeInvitation', isEqualTo: code)
                  .limit(1)
                  .get();

              if (snap.docs.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Code invalide')),
                );
                return;
              }

              final docRef = snap.docs.first.reference;

              await docRef.update({
                'membres': FieldValue.arrayUnion([uid]),
              });

              Navigator.pop(ctx);
            },
            child: const Text('Rejoindre'),
          ),
        ],
      );
    },
  );
}

void _showDeletePlanningDialog(
  BuildContext context, {
  required String planningId,
  required String planningName,
}) {
  showDialog(
    context: context,
    builder: (ctx) {
      return AlertDialog(
        title: const Text('Supprimer le planning'),
        content: Text(
          'Voulez-vous vraiment supprimer le planning « $planningName » et toutes ses tâches ?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx); // fermer le dialog
              await _deletePlanning(context, planningId);
            },
            child: const Text(
              'Supprimer',
              style: TextStyle(color: Colors.red),
            ),
          ),
        ],
      );
    },
  );
}

Future<void> _deletePlanning(BuildContext context, String planningId) async {
  final firestore = FirebaseFirestore.instance;
  final planningRef = firestore.collection('plannings').doc(planningId);

  try {
    // 1) Supprimer toutes les tâches de ce planning
    final tasksSnap = await planningRef.collection('tasks').get();
    final batch = firestore.batch();

    for (final doc in tasksSnap.docs) {
      batch.delete(doc.reference);
    }

    // 2) Supprimer le document du planning
    batch.delete(planningRef);

    await batch.commit();

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Planning supprimé avec succès')),
    );
  } catch (e) {
    debugPrint('Erreur suppression planning: $e');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Erreur lors de la suppression: $e')),
    );
  }
}

String _generateInviteCode() {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final millis = DateTime.now().millisecondsSinceEpoch;
  String code = '';
  for (int i = 0; i < 6; i++) {
    code += chars[(millis + i * 13) % chars.length];
  }
  return code;
}
