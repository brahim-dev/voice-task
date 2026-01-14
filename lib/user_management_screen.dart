import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

class UserManagementScreen extends StatelessWidget {
  const UserManagementScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final usersQuery =
        FirebaseFirestore.instance.collection('users'); // pas d’orderBy pour éviter index

    return Scaffold(
      appBar: AppBar(
        title: const Text('Gestion des utilisateurs'),
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: usersQuery.snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Text(
                'Erreur Firestore : ${snapshot.error}',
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
                'Aucun utilisateur pour le moment.',
                textAlign: TextAlign.center,
              ),
            );
          }

          return ListView.separated(
            itemCount: docs.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final doc = docs[index];
              final data = doc.data() as Map<String, dynamic>;

              final fullName = data['fullName'] as String? ?? 'Sans nom';
              final email = data['email'] as String? ?? '';
              final isAdmin = (data['isAdmin'] as bool?) ?? false;
              final status = (data['status'] as String?) ?? 'pending';

              Color statusColor;
              String statusLabel;
              switch (status) {
                case 'active':
                  statusColor = Colors.green;
                  statusLabel = 'Actif';
                  break;
                case 'blocked':
                  statusColor = Colors.red;
                  statusLabel = 'Bloqué';
                  break;
                default:
                  statusColor = Colors.orange;
                  statusLabel = 'En attente';
              }

              return ListTile(
                title: Text(fullName),
                subtitle: Text(email),
                leading: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      isAdmin ? Icons.verified_user : Icons.person,
                      color: isAdmin ? Colors.indigo : null,
                    ),
                  ],
                ),
                trailing: PopupMenuButton<String>(
                  tooltip: 'Actions',
                  onSelected: (value) async {
                    if (value == 'make_admin') {
                      await doc.reference.update({'isAdmin': true});
                    } else if (value == 'remove_admin') {
                      await doc.reference.update({'isAdmin': false});
                    } else if (value == 'activate') {
                      await doc.reference.update({'status': 'active'});
                    } else if (value == 'block') {
                      await doc.reference.update({'status': 'blocked'});
                    }
                  },
                  itemBuilder: (_) {
                    final items = <PopupMenuEntry<String>>[];

                    if (status != 'active') {
                      items.add(
                        const PopupMenuItem(
                          value: 'activate',
                          child: Row(
                            children: [
                              Icon(Icons.check_circle, size: 18),
                              SizedBox(width: 8),
                              Text('Activer'),
                            ],
                          ),
                        ),
                      );
                    }

                    if (status != 'blocked') {
                      items.add(
                        const PopupMenuItem(
                          value: 'block',
                          child: Row(
                            children: [
                              Icon(Icons.block, size: 18),
                              SizedBox(width: 8),
                              Text('Bloquer'),
                            ],
                          ),
                        ),
                      );
                    }

                    items.add(
                      const PopupMenuItem(
                        value: 'make_admin',
                        child: Row(
                          children: [
                            Icon(Icons.admin_panel_settings, size: 18),
                            SizedBox(width: 8),
                            Text('Donner rôle admin'),
                          ],
                        ),
                      ),
                    );

                    if (isAdmin) {
                      items.add(
                        const PopupMenuItem(
                          value: 'remove_admin',
                          child: Row(
                            children: [
                              Icon(Icons.remove_moderator, size: 18),
                              SizedBox(width: 8),
                              Text('Retirer rôle admin'),
                            ],
                          ),
                        ),
                      );
                    }

                    return items;
                  },
                ),
                subtitleTextStyle: TextStyle(color: Colors.grey[700]),
                onTap: () {},
              );
            },
          );
        },
      ),
    );
  }
}
