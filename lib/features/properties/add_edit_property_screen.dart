import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/api/api_exception.dart';
import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/utils/device_location.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets/widgets.dart';
import 'widgets/area_picker_sheet.dart';

class AddEditPropertyScreen extends ConsumerStatefulWidget {
  const AddEditPropertyScreen({super.key, this.propertyId});

  final String? propertyId;

  @override
  ConsumerState<AddEditPropertyScreen> createState() =>
      _AddEditPropertyScreenState();
}

class _AddEditPropertyScreenState extends ConsumerState<AddEditPropertyScreen> {
  final _formKey = GlobalKey<FormState>();

  Property? get _existing => widget.propertyId == null
      ? null
      : ref.read(propertyByIdProvider(widget.propertyId));

  late final _nicknameCtrl = TextEditingController(text: _existing?.nickname);
  late final _areaCtrl = TextEditingController(text: _existing?.area);
  late final _cityCtrl = TextEditingController(text: _existing?.city);
  late final _addressCtrl = TextEditingController(text: _existing?.address);
  late PropertyKind _kind = _existing?.kind ?? PropertyKind.house;
  late bool _isPrimary = _existing?.isPrimary ?? false;

  // Where the home is, from "Use my current location". Kept while the area
  // is the one the location gave; choosing another area drops it.
  late double? _latitude = _existing?.latitude;
  late double? _longitude = _existing?.longitude;
  String? _locatedArea;
  bool _locating = false;
  String? _locationNote;
  bool _locationIsProblem = false;
  bool _offerSettings = false;

  @override
  void dispose() {
    _nicknameCtrl.dispose();
    _areaCtrl.dispose();
    _cityCtrl.dispose();
    _addressCtrl.dispose();
    super.dispose();
  }

  bool _saving = false;
  Map<String, String> _fieldErrors = const {};
  String? _error;

  Future<void> _save() async {
    if (_saving || !(_formKey.currentState?.validate() ?? false)) return;
    final notifier = ref.read(propertiesProvider.notifier);
    final existing = _existing;
    setState(() {
      _saving = true;
      _fieldErrors = const {};
      _error = null;
    });

    try {
      if (existing == null) {
        await notifier.add(
          Property(
            id: '',
            nickname: _nicknameCtrl.text.trim(),
            area: _areaCtrl.text.trim(),
            city: _cityCtrl.text.trim(),
            address: _addressCtrl.text.trim(),
            kind: _kind,
            latitude: _latitude,
            longitude: _longitude,
          ),
          makePrimary: _isPrimary,
        );
      } else {
        await notifier.save(
          Property(
            id: existing.id,
            nickname: _nicknameCtrl.text.trim(),
            area: _areaCtrl.text.trim(),
            city: _cityCtrl.text.trim(),
            address: _addressCtrl.text.trim(),
            kind: _kind,
            isPrimary: existing.isPrimary,
            ghanaPostGps: existing.ghanaPostGps,
            latitude: _latitude,
            longitude: _longitude,
          ),
          makePrimary: _isPrimary,
        );
      }
      if (mounted) context.pop();
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _fieldErrors = error is ApiException ? error.fieldErrors : const {};
        _error = _fieldErrors.isEmpty ? errorMessage(error) : null;
      });
    }
  }

  /// Reads the phone's location, saves it with the home and fills in the
  /// area GRID serves there.
  Future<void> _useLocation() async {
    setState(() {
      _locating = true;
      _locationNote = null;
      _offerSettings = false;
    });
    try {
      final here = await ref.read(deviceLocationProvider).current();
      final match = await ref
          .read(servicesApiProvider)
          .locate(here.latitude, here.longitude);
      if (!mounted) return;
      setState(() {
        _latitude = here.latitude;
        _longitude = here.longitude;
        final area = match.area;
        if (match.served && area != null) {
          _areaCtrl.text = area.name;
          _locatedArea = area.name;
          if (_cityCtrl.text.trim().isEmpty) _cityCtrl.text = area.city;
          _locationNote = 'Location saved. This home is in ${area.name}.';
          _locationIsProblem = false;
        } else {
          _locatedArea = null;
          _locationNote =
              'Location saved. GRID doesn’t book services here yet, but you '
              'can still pay bills for this home.';
          _locationIsProblem = true;
        }
      });
    } on LocationProblem catch (problem) {
      if (!mounted) return;
      setState(() {
        _locationNote = problem.message;
        _locationIsProblem = true;
        _offerSettings = problem.openSettings;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _locationNote = errorMessage(error);
        _locationIsProblem = true;
      });
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _pickArea() async {
    final choice = await showAreaPicker(context, current: _areaCtrl.text);
    if (choice == null || !mounted) return;
    setState(() {
      _areaCtrl.text = choice.name;
      final area = choice.area;
      if (area != null && _cityCtrl.text.trim().isEmpty) {
        _cityCtrl.text = area.city;
      }
      // A different area than the location gave: the saved point is wrong now.
      if (choice.name != _locatedArea) {
        _latitude = null;
        _longitude = null;
        _locatedArea = null;
        _locationNote = null;
      }
    });
  }

  Future<void> _delete() async {
    final existing = _existing!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this home?'),
        content: Text(
          '"${existing.nickname}" will be removed. Its linked utility '
          'accounts stay saved but become unlinked.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep it'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false) || !mounted) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(propertiesProvider.notifier).remove(existing.id);
      if (mounted) context.go('/properties');
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = errorMessage(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = _existing != null;

    return Scaffold(
      appBar: AppHeader(
        title: isEditing ? 'Edit home' : 'Add a home',
        onBack: () => Navigator.of(context).maybePop(),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Insets.xl),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<PropertyKind>(
                  segments: const [
                    ButtonSegment(
                      value: PropertyKind.house,
                      label: Text('House'),
                      icon: Icon(Icons.home_rounded, size: 18),
                    ),
                    ButtonSegment(
                      value: PropertyKind.apartment,
                      label: Text('Apartment'),
                      icon: Icon(Icons.apartment_rounded, size: 18),
                    ),
                    ButtonSegment(
                      value: PropertyKind.office,
                      label: Text('Office'),
                      icon: Icon(Icons.business_rounded, size: 18),
                    ),
                  ],
                  selected: {_kind},
                  onSelectionChanged: (selection) =>
                      setState(() => _kind = selection.first),
                  showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(
                    selectedBackgroundColor: AppColors.navySoft,
                    selectedForegroundColor: AppColors.navy,
                  ),
                ),
                Gaps.xl,
                OutlinedButton.icon(
                  onPressed: _locating || _saving ? null : _useLocation,
                  icon: _locating
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.my_location_rounded, size: 19),
                  label: Text(
                    _locating
                        ? 'Finding your location…'
                        : _latitude != null
                        ? 'Update location'
                        : 'Use my current location',
                  ),
                ),
                if (_locationNote case final note?) ...[
                  Gaps.sm,
                  _locationIsProblem
                      ? InfoBanner.warning(message: note)
                      : InfoBanner(
                          message: note,
                          icon: Icons.check_circle_outline_rounded,
                        ),
                  if (_offerSettings)
                    TextButton(
                      onPressed: () =>
                          ref.read(deviceLocationProvider).openSettings(),
                      child: const Text('Open settings'),
                    ),
                ],
                Gaps.xl,
                TextFormField(
                  controller: _nicknameCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    errorText: _fieldErrors['nickname'],
                    labelText: 'Nickname',
                    hintText: "e.g. My Home, Mum's House",
                  ),
                  validator: (v) => Validators.notEmpty(v, label: 'Nickname'),
                ),
                Gaps.lg,
                TextFormField(
                  controller: _addressCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    errorText: _fieldErrors['address'],
                    labelText: 'Street address',
                    hintText: 'e.g. 45 Mensah Wood Ave',
                  ),
                  validator: (v) => Validators.notEmpty(v, label: 'Address'),
                ),
                Gaps.lg,
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _areaCtrl,
                        readOnly: true,
                        onTap: _pickArea,
                        decoration: InputDecoration(
                          errorText: _fieldErrors['area'],
                          labelText: 'Area',
                          hintText: 'Choose',
                          suffixIcon: const Icon(Icons.expand_more_rounded),
                        ),
                        validator: (v) => Validators.notEmpty(v, label: 'Area'),
                      ),
                    ),
                    Gaps.md,
                    Expanded(
                      child: TextFormField(
                        controller: _cityCtrl,
                        textCapitalization: TextCapitalization.words,
                        decoration: InputDecoration(
                          errorText: _fieldErrors['city'],
                          labelText: 'City',
                          hintText: 'e.g. Accra',
                        ),
                        validator: (v) => Validators.notEmpty(v, label: 'City'),
                      ),
                    ),
                  ],
                ),
                Gaps.sm,
                SwitchListTile(
                  value: _isPrimary,
                  // The primary home only changes by choosing another one.
                  onChanged: (_existing?.isPrimary ?? false)
                      ? null
                      : (v) => setState(() => _isPrimary = v),
                  title: const Text('Primary home'),
                  subtitle: const Text('Selected by default across the app'),
                  contentPadding: EdgeInsets.zero,
                  activeTrackColor: AppColors.navy,
                ),
                if (_error case final error?) ...[
                  Gaps.lg,
                  InfoBanner.warning(message: error),
                ],
                Gaps.xl,
                PrimaryButton(
                  label: isEditing ? 'Save changes' : 'Add home',
                  busy: _saving,
                  onPressed: _save,
                ),
                if (isEditing) ...[
                  Gaps.sm,
                  TextButton.icon(
                    onPressed: _saving ? null : _delete,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.danger,
                    ),
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: const Text('Remove home'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
