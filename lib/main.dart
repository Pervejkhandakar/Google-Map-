
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

void main() {
  runApp(const MyApp());
}
class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Google Map',
      theme: ThemeData(
        colorSchemeSeed: Colors.blue,
        useMaterial3: true,
      ),
      home: const MapScreen(),
    );
  }
}

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final MapController mapController = MapController();

  final TextEditingController searchController =
  TextEditingController();

  LatLng currentLocation =
  const LatLng(23.8103, 90.4125);

  LatLng? destination;

  List<LatLng> routePoints = [];
  List<dynamic> searchResults = [];

  List<String> currentPhotos = [];
  List<String> destinationPhotos = [];

  String currentLocationName = 'Getting location...';
  String destinationName = 'Select a destination';

  String selectedMode = 'motorcycle';

  String distance = '';
  String duration = '';

  bool searching = false;
  bool loadingRoute = false;
  bool loadingCurrentPhotos = false;
  bool loadingDestinationPhotos = false;
  bool locationLoading = false;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      getCurrentLocation();
    });
  }

  // =========================================
  // LOCATION NAME - REVERSE GEOCODING
  // =========================================

  Future<String> getLocationName(LatLng point) async {
    try {
      final url = Uri.https(
        'nominatim.openstreetmap.org',
        '/reverse',
        {
          'lat': point.latitude.toString(),
          'lon': point.longitude.toString(),
          'format': 'jsonv2',
          'zoom': '18',
        },
      );

      final response = await http.get(
        url,
        headers: {
          'User-Agent': 'PacticeFlutterMap/1.0',
        },
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);

        return data['display_name'] ??
            'Unknown Location';
      }
    } catch (e) {
      debugPrint('Location name error: $e');
    }

    return 'Location not found';
  }

  // =========================================
  // LOCATION PHOTOS - WIKIMEDIA
  // =========================================

  Future<List<String>> searchLocationPhotos(
      String placeName) async {
    try {
      final searchName = placeName.split(',').first;

      final url = Uri.https(
        'commons.wikimedia.org',
        '/w/api.php',
        {
          'action': 'query',
          'generator': 'search',
          'gsrsearch': searchName,
          'gsrnamespace': '6',
          'gsrlimit': '5',
          'prop': 'imageinfo',
          'iiprop': 'url',
          'iiurlwidth': '500',
          'format': 'json',
        },
      );

      final response = await http.get(
        url,
        headers: {
          'User-Agent': 'PacticeFlutterMap/1.0',
        },
      );

      if (response.statusCode != 200) {
        return [];
      }

      final data = jsonDecode(response.body);
      final pages = data['query']?['pages'];

      final List<String> images = [];

      if (pages != null) {
        for (final page in pages.values) {
          final info = page['imageinfo'];

          if (info != null && info.isNotEmpty) {
            final image =
                info[0]['thumburl'] ?? info[0]['url'];

            if (image != null) {
              images.add(image);
            }
          }
        }
      }

      return images;
    } catch (e) {
      debugPrint('Photo error: $e');
      return [];
    }
  }

  // =========================================
  // CURRENT LOCATION
  // =========================================

  Future<void> getCurrentLocation() async {
    if (locationLoading) return;

    setState(() {
      locationLoading = true;
    });

    try {
      final enabled =
      await Geolocator.isLocationServiceEnabled();

      if (!enabled) {
        showMessage('Please enable GPS');
        return;
      }

      LocationPermission permission =
      await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission =
        await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        showMessage('Location permission denied');
        return;
      }

      final position =
      await Geolocator.getCurrentPosition(
        locationSettings:
        const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );

      final location = LatLng(
        position.latitude,
        position.longitude,
      );

      if (!mounted) return;

      setState(() {
        currentLocation = location;
        currentLocationName = 'Finding address...';
        currentPhotos = [];
      });

      final name = await getLocationName(location);

      if (!mounted) return;

      setState(() {
        currentLocationName = name;
        loadingCurrentPhotos = true;
      });

      final images = await searchLocationPhotos(name);

      if (!mounted) return;

      setState(() {
        currentPhotos = images;
        loadingCurrentPhotos = false;
      });

      if (destination != null) {
        await getRoute(destination!);
      } else {
        mapController.move(location, 15);
      }
    } catch (e) {
      showMessage('GPS error: $e');
    } finally {
      if (mounted) {
        setState(() {
          locationLoading = false;
          loadingCurrentPhotos = false;
        });
      }
    }
  }

  // =========================================
  // DESTINATION SELECTION
  // =========================================

  Future<void> selectDestination(LatLng point) async {
    setState(() {
      destination = point;
      destinationName = 'Finding location...';
      destinationPhotos = [];
      searchResults = [];
    });

    final name = await getLocationName(point);

    if (!mounted) return;

    setState(() {
      destinationName = name;
      loadingDestinationPhotos = true;
    });

    final images = await searchLocationPhotos(name);

    if (!mounted) return;

    setState(() {
      destinationPhotos = images;
      loadingDestinationPhotos = false;
    });

    await getRoute(point);
  }

  // =========================================
  // SEARCH PLACES
  // =========================================

  Future<void> searchPlaces(String query) async {
    if (query.trim().isEmpty) return;

    setState(() {
      searching = true;
      searchResults = [];
    });

    try {
      final url = Uri.https(
        'nominatim.openstreetmap.org',
        '/search',
        {
          'q': query,
          'format': 'jsonv2',
          'limit': '6',
          'countrycodes': 'bd',
        },
      );

      final response = await http.get(
        url,
        headers: {
          'User-Agent': 'PacticeFlutterMap/1.0',
        },
      );

      if (response.statusCode != 200) {
        throw Exception('Search failed');
      }

      final data = jsonDecode(response.body);

      if (!mounted) return;

      setState(() {
        searchResults = data;
      });
    } catch (e) {
      showMessage('Search error: $e');
    } finally {
      if (mounted) {
        setState(() {
          searching = false;
        });
      }
    }
  }

  // =========================================
  // SELECT SEARCH RESULT
  // =========================================

  Future<void> selectPlace(dynamic place) async {
    final point = LatLng(
      double.parse(place['lat']),
      double.parse(place['lon']),
    );

    searchController.text = place['display_name'];

    FocusScope.of(context).unfocus();

    await selectDestination(point);
  }

  // =========================================
  // ROUTE - WALKING / MOTORCYCLE / BUS
  // =========================================

  Future<void> getRoute(
      LatLng end, {
        String? mode,
      }) async {
    final travelMode = mode ?? selectedMode;

    setState(() {
      loadingRoute = true;
      routePoints = [];
      distance = '';
      duration = '';
    });

    try {
      String baseUrl;

      if (travelMode == 'walking') {
        baseUrl =
        'https://routing.openstreetmap.de/routed-foot/route/v1/driving';
      } else {
        // Motorcycle and Bus road routing
        baseUrl =
        'https://router.project-osrm.org/route/v1/driving';
      }

      final url = Uri.parse(
        '$baseUrl/'
            '${currentLocation.longitude},${currentLocation.latitude};'
            '${end.longitude},${end.latitude}'
            '?overview=full&geometries=geojson',
      );

      final response = await http.get(url);

      if (response.statusCode != 200) {
        throw Exception('Routing server unavailable');
      }

      final data = jsonDecode(response.body);

      if (data['code'] != 'Ok' ||
          (data['routes'] as List).isEmpty) {
        throw Exception('Route not found');
      }

      final route = data['routes'][0];

      final points =
      (route['geometry']['coordinates'] as List).map((p) {
        return LatLng(
          (p[1] as num).toDouble(),
          (p[0] as num).toDouble(),
        );
      }).toList();

      final meters =
      (route['distance'] as num).toDouble();

      final seconds =
      (route['duration'] as num).toDouble();

      if (!mounted) return;

      setState(() {
        routePoints = points;
        distance =
            (meters / 1000).toStringAsFixed(2);
        duration =
            (seconds / 60).ceil().toString();
      });

      mapController.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints([
            currentLocation,
            end,
          ]),
          padding: const EdgeInsets.all(80),
        ),
      );
    } catch (e) {
      showMessage('Route error: $e');
    } finally {
      if (mounted) {
        setState(() {
          loadingRoute = false;
        });
      }
    }
  }

  // =========================================
  // TRANSPORT SELECTION
  // =========================================

  void changeTransport(String mode) {
    if (destination == null) return;

    setState(() {
      selectedMode = mode;
    });

    getRoute(destination!, mode: mode);
  }

  // =========================================
  // CLEAR MAP
  // =========================================

  void clearMap() {
    setState(() {
      destination = null;
      destinationName = 'Select a destination';
      destinationPhotos = [];
      routePoints = [];
      distance = '';
      duration = '';
      searchResults = [];
      searchController.clear();
    });
  }

  // =========================================
  // MESSAGE
  // =========================================

  void showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
      ),
    );
  }

  // =========================================
  // IMAGE LIST
  // =========================================

  Widget photoList(
      List<String> images,
      bool loading,
      ) {
    if (loading) {
      return const SizedBox(
        height: 90,
        child: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (images.isEmpty) {
      return const SizedBox(
        height: 35,
        child: Text('No photos available'),
      );
    }

    return SizedBox(
      height: 100,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: images.length,
        itemBuilder: (context, index) {
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.network(
                images[index],
                width: 125,
                height: 100,
                fit: BoxFit.cover,
                loadingBuilder:
                    (context, child, progress) {
                  if (progress == null) return child;

                  return const SizedBox(
                    width: 125,
                    child: Center(
                      child: CircularProgressIndicator(),
                    ),
                  );
                },
                errorBuilder: (context, error, stack) {
                  return Container(
                    width: 125,
                    color: Colors.grey.shade200,
                    child: const Icon(Icons.broken_image),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }

  // =========================================
  // LOCATION INFORMATION CARD
  // =========================================

  Widget locationCard() {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(
                  Icons.my_location,
                  color: Colors.blue,
                ),
                SizedBox(width: 8),
                Text(
                  'Current Location',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 6),

            Text(
              currentLocationName,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),

            const SizedBox(height: 8),

            photoList(
              currentPhotos,
              loadingCurrentPhotos,
            ),

            const Divider(height: 24),

            const Row(
              children: [
                Icon(
                  Icons.location_on,
                  color: Colors.red,
                ),
                SizedBox(width: 8),
                Text(
                  'Destination',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 6),

            Text(
              destinationName,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),

            const SizedBox(height: 8),

            photoList(
              destinationPhotos,
              loadingDestinationPhotos,
            ),
          ],
        ),
      ),
    );
  }

  // =========================================
  // JOURNEY CARD
  // =========================================

  Widget journeyCard() {
    return Card(
      elevation: 8,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Your Journey',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 4),

            // Transport options

            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('🚶 Walking'),
                  selected: selectedMode == 'walking',
                  onSelected: (value) {
                    if (value) {
                      changeTransport('walking');
                    }
                  },
                ),

                ChoiceChip(
                  label: const Text('🏍️ Motorcycle'),
                  selected: selectedMode == 'motorcycle',
                  onSelected: (value) {
                    if (value) {
                      changeTransport('motorcycle');
                    }
                  },
                ),

                ChoiceChip(
                  label: const Text('🚌 Bus'),
                  selected: selectedMode == 'bus',
                  onSelected: (value) {
                    if (value) {
                      changeTransport('bus');
                    }
                  },
                ),
              ],
            ),

            const SizedBox(height: 5),

            if (loadingRoute)
              const LinearProgressIndicator()
            else
              Row(
                mainAxisAlignment:
                MainAxisAlignment.spaceAround,
                children: [
                  Column(
                    children: [
                      const Icon(Icons.route, size: 26),
                      const Text('Distance'),
                      Text(
                        distance.isEmpty
                            ? '--'
                            : '$distance KM',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),

                  Column(
                    children: [
                      const Icon(Icons.access_time, size: 26),
                      const Text('Estimated Time'),
                      Text(
                        duration.isEmpty
                            ? '--'
                            : '$duration min',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  // =========================================
  // MAIN UI
  // =========================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Google Map'),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Clear map',
            onPressed: clearMap,
          ),
        ],
      ),

      body: Stack(
        children: [
          // MAP

          FlutterMap(
            mapController: mapController,
            options: MapOptions(
              initialCenter: currentLocation,
              initialZoom: 13,
              minZoom: 3,
              maxZoom: 18,

              onTap: (tapPosition, point) {
                FocusScope.of(context).unfocus();
                selectDestination(point);
              },
            ),

            children: [
              // Map layer

              TileLayer(
                urlTemplate:
                'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName:
                'com.example.pactice',
              ),

              // Route

              if (routePoints.isNotEmpty)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: routePoints,
                      strokeWidth: 6,
                      color: Colors.blue,
                    ),
                  ],
                ),

              // Markers

              MarkerLayer(
                markers: [
                  Marker(
                    point: currentLocation,
                    width: 45,
                    height: 45,
                    child: const Icon(
                      Icons.my_location,
                      color: Colors.blue,
                      size: 35,
                    ),
                  ),

                  if (destination != null)
                    Marker(
                      point: destination!,
                      width: 50,
                      height: 50,
                      child: const Icon(
                        Icons.location_pin,
                        color: Colors.red,
                        size: 48,
                      ),
                    ),
                ],
              ),
            ],
          ),

          // SEARCH BAR

          Positioned(
            top: 10,
            left: 12,
            right: 12,
            child: Column(
              children: [
                Material(
                  elevation: 5,
                  borderRadius: BorderRadius.circular(12),
                  child: TextField(
                    controller: searchController,
                    onSubmitted: searchPlaces,
                    decoration: InputDecoration(
                      hintText: 'Search Station or Place',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.search),
                        onPressed: () {
                          searchPlaces(searchController.text);
                        },
                      ),
                      border: InputBorder.none,
                      contentPadding:
                      const EdgeInsets.all(16),
                    ),
                  ),
                ),

                if (searching)
                  const LinearProgressIndicator(),

                if (searchResults.isNotEmpty)
                  Container(
                    constraints:
                    const BoxConstraints(maxHeight: 200),
                    color: Colors.white,
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: searchResults.length,
                      itemBuilder: (context, index) {
                        final place = searchResults[index];

                        return ListTile(
                          leading: const Icon(
                            Icons.location_on,
                            color: Colors.red,
                          ),
                          title: Text(
                            place['display_name'],
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () {
                            selectPlace(place);
                          },
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),

          // BOTTOM INFORMATION

          Positioned(
            left: 10,
            right: 10,
            bottom: 5,
            child: SafeArea(
              top: false,

              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight:
                  MediaQuery.of(context).size.height * 0.21,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      if (destination != null)
                        journeyCard(),

                      const SizedBox(height: 2),

                      locationCard(),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // MAP BUTTONS

          Positioned(
            right: 12,
            bottom: destination == null ? 20 : 300,
            child: Column(
              children: [
                FloatingActionButton.small(
                  heroTag: 'zoom_in',
                  onPressed: () {
                    mapController.move(
                      mapController.camera.center,
                      mapController.camera.zoom + 1,
                    );
                  },
                  child: const Icon(Icons.add),
                ),

                const SizedBox(height: 8),

                FloatingActionButton.small(
                  heroTag: 'zoom_out',
                  onPressed: () {
                    mapController.move(
                      mapController.camera.center,
                      mapController.camera.zoom - 1,
                    );
                  },
                  child: const Icon(Icons.remove),
                ),

                const SizedBox(height: 8),

                FloatingActionButton(
                  heroTag: 'gps',
                  onPressed: getCurrentLocation,
                  child: locationLoading
                      ? const Padding(
                    padding: EdgeInsets.all(16),
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2,
                    ),
                  )
                      : const Icon(Icons.my_location),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }
}
