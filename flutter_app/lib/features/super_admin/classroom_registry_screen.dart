import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/config/env.dart';

final classroomsProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  final rows = await Supabase.instance.client
      .from('classrooms')
      .select()
      .order('building')
      .order('room_number');
  return List<Map<String, dynamic>>.from(rows);
});

class ClassroomRegistryScreen extends ConsumerStatefulWidget {
  const ClassroomRegistryScreen({super.key});

  @override
  ConsumerState<ClassroomRegistryScreen> createState() => _ClassroomRegistryScreenState();
}

class _ClassroomRegistryScreenState extends ConsumerState<ClassroomRegistryScreen> {
  String _filter = 'All';

  Future<void> _registerRoomDialog() async {
    final numberCtrl = TextEditingController();
    final buildingCtrl = TextEditingController(text: 'Academic Block A');
    final capacityCtrl = TextEditingController(text: '50');
    String roomType = 'Regular Classroom';

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
        child: StatefulBuilder(
          builder: (ctx, setModalState) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Register University Room', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 12),
              TextField(controller: numberCtrl, decoration: const InputDecoration(labelText: 'Room Number / Name')),
              TextField(controller: buildingCtrl, decoration: const InputDecoration(labelText: 'Building')),
              DropdownButtonFormField<String>(
                value: roomType,
                items: const [
                  DropdownMenuItem(value: 'Regular Classroom', child: Text('Regular Classroom')),
                  DropdownMenuItem(value: 'Computer Laboratory', child: Text('Computer Laboratory')),
                  DropdownMenuItem(value: 'Science Laboratory', child: Text('Science Laboratory')),
                  DropdownMenuItem(value: 'Other Laboratory', child: Text('Other Laboratory')),
                ],
                onChanged: (v) => setModalState(() => roomType = v ?? 'Regular Classroom'),
                decoration: const InputDecoration(labelText: 'Room Type'),
              ),
              TextField(
                controller: capacityCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Capacity'),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () async {
                  final token = Supabase.instance.client.auth.currentSession?.accessToken;
                  await http.post(
                    Uri.parse('${AppEnv.apiBaseUrl}/api/v1/admin/classrooms'),
                    headers: {
                      'Authorization': 'Bearer $token',
                      'Content-Type': 'application/json',
                    },
                    body: jsonEncode({
                      'room_number': numberCtrl.text.trim(),
                      'building': buildingCtrl.text.trim(),
                      'room_type': roomType,
                      'capacity': int.tryParse(capacityCtrl.text) ?? 50,
                      'facilities': ['Projector', 'Whiteboard'],
                      'is_available': true,
                    }),
                  );
                  ref.invalidate(classroomsProvider);
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Save Room'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final roomsAsync = ref.watch(classroomsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('University Classroom Registry (45)')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _registerRoomDialog,
        icon: const Icon(Icons.meeting_room_outlined),
        label: const Text('Register Room'),
      ),
      body: roomsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text('Error: $err')),
        data: (rooms) {
          final regularCount = rooms.where((r) => r['room_type'] == 'Regular Classroom').length;
          final labCount = rooms.length - regularCount;
          final visible = _filter == 'All'
              ? rooms
              : _filter == 'Regular'
                  ? rooms.where((r) => r['room_type'] == 'Regular Classroom').toList()
                  : rooms.where((r) => r['room_type'] != 'Regular Classroom').toList();

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('${rooms.length} Total · $regularCount Regular Classrooms · $labCount Laboratories'),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'All', label: Text('All')),
                  ButtonSegment(value: 'Regular', label: Text('Regular')),
                  ButtonSegment(value: 'Labs', label: Text('Labs')),
                ],
                selected: {_filter},
                onSelectionChanged: (s) => setState(() => _filter = s.first),
              ),
              const SizedBox(height: 12),
              ...visible.map(
                (r) => Card(
                  child: ListTile(
                    title: Text('${r['room_number']} · ${r['building']}'),
                    subtitle: Text('${r['room_type']} · ${r['capacity']} seats'),
                    trailing: Text((r['is_available'] as bool? ?? true) ? 'Available' : 'Inactive'),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
