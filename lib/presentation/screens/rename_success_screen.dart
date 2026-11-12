import 'package:flutter/material.dart';

import '../../application/controllers/switch_fleet_controller.dart';
import '../../domain/entities/switch_device.dart';
import '../l10n/app_strings.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_assets.dart';

/// Device rename and room assignment screen shown after onboarding.
class RenameSuccessScreen extends StatefulWidget {
  const RenameSuccessScreen({
    super.key,
    required this.device,
    required this.fleetController,
    required this.onFinish,
  });

  final SwitchDevice device;
  final SwitchFleetController fleetController;
  final VoidCallback onFinish;

  @override
  State<RenameSuccessScreen> createState() => _RenameSuccessScreenState();
}

class _RenameSuccessScreenState extends State<RenameSuccessScreen> {
  late final TextEditingController _nameController;
  late String _selectedRoom;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.device.name);
    final rooms = widget.fleetController.availableRooms;
    _selectedRoom = widget.device.room.isNotEmpty
        ? widget.device.room
        : (rooms.isNotEmpty ? rooms.first : 'Sala');
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _promptAddRoom() {
    final ctrl = TextEditingController();
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.cardSurface,
        title: Text(s.isEs ? 'Nueva habitación' : 'New Room'),
        content: TextField(
          controller: ctrl,
          decoration: InputDecoration(
            hintText: s.isEs ? 'Ej. Garaje / Terraza' : 'e.g. Garage / Patio',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () {
              final r = ctrl.text.trim();
              if (r.isNotEmpty) {
                widget.fleetController.addCustomRoom(r);
                setState(() => _selectedRoom = r);
              }
              Navigator.of(ctx).pop();
            },
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _saveAndFinish() async {
    setState(() => _saving = true);
    await widget.fleetController.renameAndAssignRoom(
      widget.device,
      name: _nameController.text,
      room: _selectedRoom,
    );
    if (!mounted) return;
    widget.onFinish();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = UiPreferencesScope.of(context).strings;
    final rooms = widget.fleetController.availableRooms;

    return Scaffold(
      appBar: AppBar(title: Text(s.renameSuccessTitle)),
      body: ListView(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(AppTokens.spaceXl),
            decoration: BoxDecoration(
              color: p.cardSurface,
              borderRadius: BorderRadius.circular(AppTokens.radiusLg),
              border: Border.all(
                color: p.isDark
                    ? p.dividerLine
                    : p.dividerLine.withValues(alpha: 0.55),
              ),
              boxShadow: p.cardShadows,
            ),
            child: Column(
              children: <Widget>[
                Image.asset(AppAssets.pairSuccess, width: 76, height: 76),
                const SizedBox(height: AppTokens.spaceMd),
                Text(
                  s.localOnlySuccessTitle,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${widget.device.model} • ${widget.device.deviceId}',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: p.textSecondary),
                ),
                if (widget.device.hostIp.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: p.brandTintFill,
                      borderRadius:
                          BorderRadius.circular(AppTokens.radiusPill),
                    ),
                    child: Text(
                      s.localOnlyBadge,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: p.brandPrimary,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Text(
                  s.localOnlyProvisionNote,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    color: p.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTokens.spaceLg),
          Container(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            decoration: BoxDecoration(
              color: p.cardSurface,
              borderRadius: BorderRadius.circular(AppTokens.radiusLg),
              border: Border.all(
                color: p.isDark
                    ? p.dividerLine
                    : p.dividerLine.withValues(alpha: 0.55),
              ),
              boxShadow: p.cardShadows,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  s.isEs ? 'Nombre del interruptor' : 'Device Name',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                TextField(
                  controller: _nameController,
                  decoration: InputDecoration(
                    prefixIcon: Padding(
                      padding: const EdgeInsets.all(13),
                      child: Image.asset(
                        AppAssets.icRename,
                        width: 20,
                        height: 20,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppTokens.spaceLg),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      s.isEs ? 'Asignar habitación' : 'Assign Room',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _promptAddRoom,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: Text(s.isEs ? 'Añadir' : 'Add'),
                    ),
                  ],
                ),
                const SizedBox(height: AppTokens.spaceXs),
                Wrap(
                  spacing: AppTokens.spaceSm,
                  runSpacing: AppTokens.spaceSm,
                  children: rooms.map((room) {
                    final selected = _selectedRoom == room;
                    return ChoiceChip(
                      label: Text(room),
                      selected: selected,
                      onSelected: (_) => setState(() => _selectedRoom = room),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTokens.spaceXl),
          FilledButton(
            onPressed: _saving ? null : _saveAndFinish,
            child: Text(s.isEs ? 'Guardar y finalizar' : 'Save & Done'),
          ),
        ],
      ),
    );
  }
}

