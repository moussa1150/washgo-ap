import 'package:material_ui/material_ui.dart';

const Map<String, List<String>> carModels = {
  'Togg': ['T10X', 'T10F'],
  'Fiat': [
    'Egea',
    'Egea Cross',
    'Panda',
    '500',
    'Tipo',
    'Doblo',
    'Fiorino',
    'Linea',
    'Grande Punto',
    '500X',
  ],
  'Renault': [
    'Clio',
    'Megane',
    'Symbol',
    'Taliant',
    'Captur',
    'Kadjar',
    'Austral',
    'Kangoo',
    'Fluence',
    'Laguna',
    'Scenic',
  ],
  'Dacia': [
    'Sandero',
    'Sandero Stepway',
    'Duster',
    'Jogger',
    'Logan',
    'Lodgy',
    'Dokker',
    'Spring',
  ],
  'Peugeot': [
    '208',
    '308',
    '408',
    '508',
    '2008',
    '3008',
    '5008',
    'Partner',
    'Rifter',
    '301',
  ],
  'Citroën': [
    'C3',
    'C3 Aircross',
    'C4',
    'C4 X',
    'C5 Aircross',
    'C-Elysee',
    'Berlingo',
    'DS3',
  ],
  'Opel': [
    'Corsa',
    'Astra',
    'Insignia',
    'Crossland',
    'Grandland',
    'Mokka',
    'Combo',
    'Zafira',
  ],
  'Volkswagen': [
    'Polo',
    'Golf',
    'Passat',
    'Jetta',
    'Tiguan',
    'T-Roc',
    'T-Cross',
    'Touareg',
    'Touran',
    'Caddy',
    'Arteon',
  ],
  'Audi': [
    'A1',
    'A3',
    'A4',
    'A5',
    'A6',
    'A7',
    'A8',
    'Q2',
    'Q3',
    'Q5',
    'Q7',
    'Q8',
  ],
  'BMW': [
    '1 Series',
    '2 Series',
    '3 Series',
    '4 Series',
    '5 Series',
    '7 Series',
    'X1',
    'X3',
    'X5',
    'X6',
    'iX',
  ],
  'Mercedes-Benz': [
    'A-Class',
    'B-Class',
    'C-Class',
    'E-Class',
    'S-Class',
    'CLA',
    'GLA',
    'GLC',
    'GLE',
    'GLS',
    'Vito',
  ],
  'Škoda': [
    'Fabia',
    'Scala',
    'Octavia',
    'Superb',
    'Kamiq',
    'Karoq',
    'Kodiaq',
    'Enyaq',
  ],
  'SEAT': ['Ibiza', 'Leon', 'Arona', 'Ateca', 'Tarraco', 'Toledo'],
  'Cupra': ['Formentor', 'Leon', 'Ateca', 'Born', 'Tavascan'],
  'Volvo': ['S60', 'S90', 'V40', 'V60', 'V90', 'XC40', 'XC60', 'XC90'],
  'Ford': [
    'Fiesta',
    'Focus',
    'Mondeo',
    'Puma',
    'Kuga',
    'EcoSport',
    'Explorer',
    'Tourneo',
    'Transit',
    'Ranger',
  ],
  'Hyundai': [
    'i10',
    'i20',
    'i30',
    'Elantra',
    'Accent',
    'Bayon',
    'Kona',
    'Tucson',
    'Santa Fe',
    'IONIQ 5',
  ],
  'Kia': [
    'Picanto',
    'Rio',
    'Ceed',
    'Cerato',
    'Stonic',
    'Niro',
    'Sportage',
    'Sorento',
    'EV6',
    'EV9',
  ],
  'Toyota': [
    'Yaris',
    'Corolla',
    'Camry',
    'Auris',
    'C-HR',
    'RAV4',
    'Land Cruiser',
    'Hilux',
    'Proace',
    'Prius',
  ],
  'Honda': ['Jazz', 'Civic', 'Accord', 'City', 'HR-V', 'CR-V', 'ZR-V', 'Pilot'],
  'Nissan': [
    'Micra',
    'Juke',
    'Qashqai',
    'X-Trail',
    'Navara',
    'Juke',
    'Note',
    'Pulsar',
    'Leaf',
  ],
  'Mazda': [
    'Mazda2',
    'Mazda3',
    'Mazda6',
    'CX-3',
    'CX-30',
    'CX-5',
    'CX-60',
    'MX-5',
  ],
  'Suzuki': [
    'Swift',
    'Baleno',
    'Vitara',
    'S-Cross',
    'Jimny',
    'Ignis',
    'Alto',
    'Across',
  ],
  'Mitsubishi': [
    'Space Star',
    'ASX',
    'Eclipse Cross',
    'Outlander',
    'L200',
    'Colt',
    'Lancer',
  ],
  'Chery': [
    'Tiggo 4 Pro',
    'Tiggo 7 Pro',
    'Tiggo 8 Pro',
    'Omoda 5',
    'Arrizo 5',
    'Arrizo 8',
  ],
  'MG': ['MG3', 'MG4', 'MG5', 'MG6', 'ZS', 'HS', 'RX5', 'Marvel R'],
  'BYD': ['Atto 3', 'Dolphin', 'Seal', 'Han', 'Tang', 'Song Plus', 'Yuan Plus'],
  'Chevrolet': [
    'Spark',
    'Aveo',
    'Cruze',
    'Malibu',
    'Trax',
    'Equinox',
    'Captiva',
    'Tahoe',
  ],
  'Jeep': [
    'Renegade',
    'Compass',
    'Cherokee',
    'Grand Cherokee',
    'Wrangler',
    'Avenger',
  ],
  'Tesla': ['Model 3', 'Model S', 'Model X', 'Model Y', 'Cybertruck'],
  'Land Rover': [
    'Defender',
    'Discovery',
    'Discovery Sport',
    'Range Rover',
    'Range Rover Sport',
    'Range Rover Evoque',
    'Velar',
  ],
  'Mini': ['3 Door', '5 Door', 'Clubman', 'Countryman', 'Convertible', 'Coupe'],
  'Porsche': [
    '718 Boxster',
    '718 Cayman',
    '911',
    'Taycan',
    'Macan',
    'Cayenne',
    'Panamera',
  ],
  'Lexus': ['IS', 'ES', 'LS', 'UX', 'NX', 'RX', 'GX', 'LX'],
  'Subaru': [
    'Impreza',
    'Legacy',
    'WRX',
    'XV',
    'Crosstrek',
    'Forester',
    'Outback',
    'Solterra',
  ],
  'Jaguar': ['XE', 'XF', 'XJ', 'E-Pace', 'F-Pace', 'I-Pace', 'F-Type'],
  'DS Automobiles': ['DS 3', 'DS 4', 'DS 7', 'DS 9'],
  'Alfa Romeo': ['Giulietta', 'Giulia', 'Stelvio', 'Tonale', '4C'],
  'Maserati': ['Ghibli', 'Quattroporte', 'Levante', 'Grecale', 'MC20'],
  'Dodge': ['Charger', 'Challenger', 'Durango', 'Journey', 'Ram'],
  'Isuzu': ['D-Max', 'MU-X', 'N-Series'],
  'SsangYong': ['Tivoli', 'Korando', 'Rexton', 'Musso', 'Torres'],
  'Geely': ['Coolray', 'Azkarra', 'Monjaro', 'Emgrand', 'Geometry C'],
  'Infiniti': ['Q30', 'Q50', 'Q60', 'QX30', 'QX50', 'QX55', 'QX60', 'QX80'],
  'Acura': ['ILX', 'TLX', 'RLX', 'Integra', 'MDX', 'RDX'],
  'Polestar': ['1', '2', '3', '4'],
  'Smart': ['Fortwo', 'Forfour', '#1', '#3'],
  'Ferrari': [
    '296 GTB',
    '296 GTS',
    '458 Italia',
    '488 GTB',
    '812 Superfast',
    'F8 Tributo',
    'Roma',
    'Purosangue',
  ],
  'Lamborghini': [
    'Aventador',
    'Gallardo',
    'Huracan',
    'Murcielago',
    'Revuelto',
    'Urus',
  ],
  'Aston Martin': ['DB11', 'DB12', 'DBX', 'Rapide', 'Vantage', 'Vanquish'],
  'Lucid': ['Air', 'Gravity'],
  'Rivian': ['R1T', 'R1S'],
  'Skoda': ['Fabia', 'Scala', 'Octavia', 'Superb', 'Kamiq', 'Karoq', 'Kodiaq'],
  'Lada': ['Niva', 'Granta', 'Vesta', 'Largus', 'XRAY'],
  'Great Wall': ['Haval Jolion', 'Haval H6', 'Haval Dargo', 'Poer', 'Ora 03'],
  'Chrysler': ['300', 'Pacifica', 'Voyager'],
  'Buick': ['Encore', 'Envision', 'Enclave', 'Regal'],
  'Genesis': ['G70', 'G80', 'G90', 'GV60', 'GV70', 'GV80'],
};

const Set<String> _suvModels = {
  'T10X',
  'Duster',
  'Captur',
  'Kadjar',
  'Austral',
  '2008',
  '3008',
  '5008',
  'Tiguan',
  'T-Roc',
  'T-Cross',
  'Touareg',
  'Q2',
  'Q3',
  'Q5',
  'Q7',
  'Q8',
  'X1',
  'X3',
  'X5',
  'X6',
  'GLA',
  'GLC',
  'GLE',
  'GLS',
  'Karoq',
  'Kodiaq',
  'Formentor',
  'Ateca',
  'XC40',
  'XC60',
  'XC90',
  'Kuga',
  'Tucson',
  'Santa Fe',
  'Sportage',
  'Sorento',
  'C-HR',
  'RAV4',
  'Land Cruiser',
  'HR-V',
  'CR-V',
  'Qashqai',
  'X-Trail',
  'CX-3',
  'CX-30',
  'CX-5',
  'CX-60',
  'Vitara',
  'S-Cross',
  'Jimny',
  'ASX',
  'Outlander',
  'Tiggo 4 Pro',
  'Tiggo 7 Pro',
  'Tiggo 8 Pro',
  'Omoda 5',
  'ZS',
  'HS',
  'Atto 3',
  'Tang',
  'Song Plus',
  'Trax',
  'Equinox',
  'Captiva',
  'Renegade',
  'Compass',
  'Cherokee',
  'Grand Cherokee',
  'Wrangler',
  'Model X',
  'Model Y',
  'Defender',
  'Discovery',
  'Discovery Sport',
  'Countryman',
  'Macan',
  'Cayenne',
  'NX',
  'RX',
  'GX',
  'LX',
  'Forester',
  'Outback',
  'F-Pace',
  'E-Pace',
  'DS 7',
  'Stelvio',
  'Tonale',
  'Levante',
  'Grecale',
  'Durango',
  'MU-X',
  'Korando',
  'Rexton',
  'Tivoli',
  'Coolray',
  'Monjaro',
  'Haval Jolion',
  'Haval H6',
  'Haval Dargo',
  'Envision',
  'Enclave',
  'GV70',
  'GV80',
  'QX30',
  'QX50',
  'QX55',
  'QX60',
  'QX80',
  'MDX',
  'RDX',
  '3',
  'Gravity',
  'R1S',
  'DBX',
  'Urus',
  'Purosangue',
};

class CarBrandModelFields extends StatefulWidget {
  final String initialValue;
  final String lang;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onSuggestedType;

  const CarBrandModelFields({
    super.key,
    required this.initialValue,
    required this.lang,
    required this.onChanged,
    this.onSuggestedType,
  });

  @override
  State<CarBrandModelFields> createState() => _CarBrandModelFieldsState();
}

class _CarBrandModelFieldsState extends State<CarBrandModelFields> {
  late String brand;
  late String model;
  final FocusNode _modelFocus = FocusNode();
  TextEditingController? _brandController;
  TextEditingController? _modelController;

  @override
  void initState() {
    super.initState();
    _readInitial(widget.initialValue);
  }

  void _readInitial(String value) {
    brand = '';
    model = value;
    for (final name in carModels.keys) {
      if (model.toLowerCase().startsWith('${name.toLowerCase()} ')) {
        brand = name;
        model = model.substring(name.length).trim();
        break;
      }
    }
  }

  @override
  void didUpdateWidget(covariant CarBrandModelFields oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialValue == widget.initialValue) return;
    _readInitial(widget.initialValue);
    _brandController?.text = brand;
    _modelController?.text = model;
  }

  @override
  void dispose() {
    _modelFocus.dispose();
    super.dispose();
  }

  void _emit() {
    widget.onChanged(
      [brand, model.trim()].where((part) => part.isNotEmpty).join(' '),
    );
  }

  @override
  Widget build(BuildContext context) {
    const brandLabel = 'Marka';
    const modelLabel = 'Model';
    return Row(
      children: [
        Expanded(
          child: Autocomplete<String>(
            optionsViewOpenDirection: OptionsViewOpenDirection.up,
            initialValue: TextEditingValue(text: brand),
            optionsBuilder: (value) {
              final query = value.text.trim().toLowerCase();
              return query.isEmpty
                  ? carModels.keys
                  : carModels.keys.where(
                      (name) => name.toLowerCase().startsWith(query),
                    );
            },
            onSelected: (value) {
              setState(() {
                brand = value;
                model = '';
              });
              _emit();
              _modelFocus.requestFocus();
            },
            fieldViewBuilder: (context, controller, focusNode, onSubmitted) {
              _brandController = controller;
              return TextField(
                controller: controller,
                focusNode: focusNode,
                scrollPadding: const EdgeInsets.only(bottom: 160),
                textCapitalization: TextCapitalization.words,
                onChanged: (value) {
                  brand = value.trim();
                  _emit();
                },
                decoration: InputDecoration(
                  labelText: brandLabel,
                  prefixIcon: const Icon(Icons.directions_car),
                  suffixIcon: IconButton(
                    tooltip: 'Markaları göster',
                    icon: const Icon(Icons.arrow_drop_down),
                    onPressed: () {
                      controller.clear();
                      focusNode.requestFocus();
                    },
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Autocomplete<String>(
            optionsViewOpenDirection: OptionsViewOpenDirection.up,
            focusNode: _modelFocus,
            initialValue: TextEditingValue(text: model),
            optionsBuilder: (value) {
              final query = value.text.trim().toLowerCase();
              final options = carModels[brand] ?? const <String>[];
              return options.where(
                (name) => name.toLowerCase().startsWith(query),
              );
            },
            onSelected: (value) {
              setState(() => model = value);
              _emit();
              widget.onSuggestedType?.call(
                _suvModels.contains(value) ? 'suv' : 'sedan',
              );
            },
            fieldViewBuilder: (context, controller, focusNode, onSubmitted) {
              _modelController = controller;
              return TextField(
                controller: controller,
                focusNode: focusNode,
                scrollPadding: const EdgeInsets.only(bottom: 160),
                textCapitalization: TextCapitalization.words,
                onChanged: (value) {
                  model = value;
                  _emit();
                },
                decoration: InputDecoration(
                  labelText: modelLabel,
                  prefixIcon: const Icon(Icons.car_repair),
                  suffixIcon: IconButton(
                    tooltip: 'Modelleri göster',
                    icon: const Icon(Icons.arrow_drop_down),
                    onPressed: () {
                      controller.clear();
                      focusNode.requestFocus();
                    },
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
