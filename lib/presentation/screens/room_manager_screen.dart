import 'package:flutter/material.dart';

import '../../application/controllers/switch_fleet_controller.dart';
import '../../domain/entities/switch_device.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';

/// Room management screen for organizing devices by space.
class RoomManagerScreen extends StatefulWidget {
  const RoomManagerScreen({
    super.key,
    required this.fleetController,
  });

  final SwitchFleetController fleetController;

  @override
  State<RoomManagerScreen> createState() => _RoomManagerScreenState();
}

class _RoomManagerScreenState extends State<RoomManagerScreen> {
  final TextEditingController _newRoomCtrl = TextEditingController();

  @override
  void dispose() {
    _newRoomCtrl.dispose();
    super.dispose();
  }

  void _addRoom() {
    final name = _newRoomCtrl.text.trim();
    if (name.isEmpty) return;
    widget.fleetController.addCustomRoom(name);
    _newRoomCtrl.clear();
  }

  void _assignSwitchRoom(SwitchDevice sw, List<String> rooms) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTokens.radiusLg),
        ),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(AppTokens.spaceXl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '${s.isEs ? "Mover" : "Move"} ${sw.name}',
              style: TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: rooms.map((r) {
                return ChoiceChip(
                  label: Text(r),
                  selected: sw.room == r,
                  onSelected: (_) async {
                    Navigator.of(ctx).pop();
                    await widget.fleetController.renameAndAssignRoom(
                      sw,
                      name: sw.name,
                      room: r,
                    );
                  },
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    return ListenableBuilder(
      listenable: widget.fleetController,
      builder: (context, _) {
        final rooms = widget.fleetController.availableRooms;
        final switches = widget.fleetController.switches;

        return Scaffold(
          appBar: AppBar(title: Text(s.roomManagerTitle)),
          body: ListView(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            children: <Widget>[
              // 1. Create New Room Row
              Container(
                padding: const EdgeInsets.all(AppTokens.spaceLg),
                decoration: BoxDecoration(
                  color: p.cardSurface,
                  borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                  border: Border.all(color: p.dividerLine),
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        controller: _newRoomCtrl,
                        decoration: InputDecoration(
                          hintText: s.isEs
                              ? 'Nueva habitación (Ej. Garaje)'
                              : 'New room name (e.g. Garage)',
                        ),
                      ),
                    ),
                    const SizedBox(width: AppTokens.spaceSm),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(84, 48),
                      ),
                      onPressed: _addRoom,
                      child: Text(s.isEs ? 'Añadir' : 'Add'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppTokens.spaceLg),

              // 2. Room Inventory Summary
              Text(
                s.isEs
                    ? 'Habitaciones (${rooms.length})'
                    : 'Rooms (${rooms.length})',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: AppTokens.spaceSm),
              for (final room in rooms) ...<Widget>[
                Container(
                  margin: const EdgeInsets.only(bottom: AppTokens.spaceSm),
                  decoration: BoxDecoration(
                    color: p.cardSurface,
                    borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                    border: Border.all(color: p.dividerLine),
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      leading: Icon(
                        Icons.meeting_room_outlined,
                        color: p.brandPrimary,
                      ),
                      title: Text(
                        room,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      trailing: Text(
                        '${switches.where((d) => d.room == room).length} dev',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],

              if (switches.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppTokens.spaceLg),
                Text(
                  s.isEs
                      ? 'Asignación de interruptores'
                      : 'Switch Room Assignments',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                for (final sw in switches) ...<Widget>[
                  Container(
                    margin: const EdgeInsets.only(bottom: AppTokens.spaceSm),
                    decoration: BoxDecoration(
                      color: p.cardSurface,
                      borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                      border: Border.all(color: p.dividerLine),
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        leading: Image.asset(
                          sw.onlineLan
                              ? AppAssets.uiid32ListOnline
                              : AppAssets.uiid32ListOffline,
                          width: 32,
                          height: 32,
                        ),
                        title: Text(
                          sw.name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          sw.room.isEmpty
                              ? (s.isEs ? 'Sin habitación' : 'Unassigned')
                              : sw.room,
                        ),
                        trailing: const Icon(Icons.edit_location_alt_outlined),
                        onTap: () => _assignSwitchRoom(sw, rooms),
                      ),
                    ),
                  ),
                ],
              ],
            ],
          ),
        );
      },
    );
  }
}

