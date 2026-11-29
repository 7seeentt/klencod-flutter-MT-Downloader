import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  runApp(const MTDownloader());
}

class MTDownloader extends StatelessWidget {
  const MTDownloader({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'MT Downloader',
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0C0C12),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF9B65FF),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class Song {
  final String id;
  final String name;
  final String artist;
  final String album;
  final String image;
  final String preview;

  const Song({
    required this.id,
    required this.name,
    required this.artist,
    required this.album,
    required this.image,
    required this.preview,
  });

  factory Song.fromJson(Map<String, dynamic> json) {
    return Song(
      id: json['trackId'].toString(),
      name: json['trackName'] ?? 'Unknown',
      artist: json['artistName'] ?? 'Unknown Artist',
      album: json['collectionName'] ?? '',
      image: json['artworkUrl100'] ?? '',
      preview: json['previewUrl'] ?? '',
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final TextEditingController searchController = TextEditingController();
  final AudioPlayer player = AudioPlayer();

  List<Song> results = [];
  List<FileSystemEntity> downloads = [];

  Song? currentSong;

  bool searching = false;
  bool downloading = false;
  bool isPlaying = false;
  bool showDownloads = false;

  String errorMessage = '';

  @override
  void initState() {
    super.initState();
    loadDownloads();

    player.playerStateStream.listen((state) {
      if (!mounted) return;
      setState(() {
        isPlaying = state.playing;
      });
    });
  }

  Future<void> searchSongs(String query) async {
    if (query.trim().isEmpty) return;

    setState(() {
      searching = true;
      errorMessage = '';
      showDownloads = false;
      results = [];
    });

    try {
      final url = Uri.https(
        'itunes.apple.com',
        '/search',
        {
          'term': query.trim(),
          'media': 'music',
          'entity': 'song',
          'limit': '30',
        },
      );

      final response = await http.get(url);

      if (response.statusCode != 200) {
        throw Exception('Search failed');
      }

      final data = jsonDecode(response.body);
      final List list = data['results'] ?? [];

      final songs = list
          .where((item) =>
              item['previewUrl'] != null &&
              item['trackName'] != null)
          .map<Song>((item) => Song.fromJson(item))
          .toList();

      if (!mounted) return;

      setState(() {
        results = songs;
        searching = false;
        if (songs.isEmpty) {
          errorMessage = 'ماكو نتائج متاحة';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        searching = false;
        errorMessage = 'فشل البحث، تأكد من الإنترنت';
      });
    }
  }

  Future<void> playSong(Song song) async {
    try {
      setState(() {
        currentSong = song;
      });

      await player.stop();
      await player.setUrl(song.preview);
      await player.play();
    } catch (e) {
      if (!mounted) return;
      showMessage('تعذر تشغيل الأغنية');
    }
  }

  Future<void> downloadSong(Song song) async {
    if (downloading) return;

    setState(() {
      downloading = true;
    });

    try {
      final response = await http.get(Uri.parse(song.preview));

      if (response.statusCode != 200) {
        throw Exception('Download failed');
      }

      final directory = await getApplicationDocumentsDirectory();
      final musicFolder = Directory('${directory.path}/Music');

      if (!await musicFolder.exists()) {
        await musicFolder.create(recursive: true);
      }

      final safeName = song.name
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '')
          .trim();

      final fileName = '${safeName}_${song.id}.mp3';
      final file = File('${musicFolder.path}/$fileName');

      await file.writeAsBytes(response.bodyBytes);

      await loadDownloads();

      if (!mounted) return;

      showMessage('تم تنزيل المعاينة بنجاح');
    } catch (e) {
      if (!mounted) return;
      showMessage('فشل التنزيل');
    } finally {
      if (mounted) {
        setState(() {
          downloading = false;
        });
      }
    }
  }

  Future<void> loadDownloads() async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final musicFolder = Directory('${directory.path}/Music');

      if (!await musicFolder.exists()) {
        await musicFolder.create(recursive: true);
      }

      final files = musicFolder.listSync().where((file) {
        return file.path.toLowerCase().endsWith('.mp3');
      }).toList();

      if (!mounted) return;

      setState(() {
        downloads = files;
      });
    } catch (_) {}
  }

  Future<void> playDownloaded(FileSystemEntity file) async {
    try {
      await player.stop();
      await player.setFilePath(file.path);
      await player.play();

      if (!mounted) return;

      setState(() {
        currentSong = Song(
          id: file.path,
          name: file.path.split('/').last,
          artist: 'Downloaded',
          album: '',
          image: '',
          preview: '',
        );
      });
    } catch (_) {
      if (!mounted) return;
      showMessage('تعذر تشغيل الملف');
    }
  }

  Future<void> deleteDownload(FileSystemEntity file) async {
    try {
      await file.delete();
      await loadDownloads();
      if (!mounted) return;
      showMessage('تم حذف الملف');
    } catch (_) {
      if (!mounted) return;
      showMessage('فشل الحذف');
    }
  }

  void showMessage(String text) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: const Color(0xFF292331),
      ),
    );
  }

  @override
  void dispose() {
    searchController.dispose();
    player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            header(),
            searchBox(),
            navigation(),
            Expanded(
              child: showDownloads
                  ? downloadsPage()
                  : searchPage(),
            ),
            if (currentSong != null) playerBar(),
          ],
        ),
      ),
    );
  }

  Widget header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [
                  Color(0xFF9B65FF),
                  Color(0xFF5B35C8),
                ],
              ),
              borderRadius: BorderRadius.circular(15),
            ),
            child: const Icon(
              Icons.music_note_rounded,
              size: 29,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 12),
          const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'MT Downloader',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                'Music discovery',
                style: TextStyle(
                  color: Colors.white54,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const Spacer(),
          IconButton(
            onPressed: loadDownloads,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
    );
  }

  Widget searchBox() {
    return Padding(
      padding: const EdgeInsets.all(18),
      child: TextField(
        controller: searchController,
        textInputAction: TextInputAction.search,
        onSubmitted: searchSongs,
        decoration: InputDecoration(
          hintText: 'اسم الأغنية أو الفنان...',
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: IconButton(
            icon: const Icon(Icons.arrow_forward_rounded),
            onPressed: () => searchSongs(searchController.text),
          ),
          filled: true,
          fillColor: const Color(0xFF191922),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(17),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }

  Widget navigation() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        children: [
          navButton('بحث الأغاني', false),
          const SizedBox(width: 10),
          navButton('التنزيلات', true),
        ],
      ),
    );
  }

  Widget navButton(String text, bool downloadsTab) {
    final active = showDownloads == downloadsTab;

    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() {
            showDownloads = downloadsTab;
          });

          if (downloadsTab) loadDownloads();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 13),
          decoration: BoxDecoration(
            color: active
                ? const Color(0xFF8050E8)
                : const Color(0xFF191922),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Center(
            child: Text(
              text,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: active ? Colors.white : Colors.white60,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget searchPage() {
    if (searching) {
      return const Center(
        child: CircularProgressIndicator(),
      );
    }

    if (errorMessage.isNotEmpty) {
      return Center(
        child: Text(
          errorMessage,
          style: const TextStyle(color: Colors.white60),
        ),
      );
    }

    if (results.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.headphones_rounded,
              size: 70,
              color: Color(0xFF8050E8),
            ),
            SizedBox(height: 15),
            Text(
              'ابحث عن أغنيتك المفضلة',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
            SizedBox(height: 8),
            Text(
              'اكتب اسم أغنية أو فنان',
              style: TextStyle(color: Colors.white54),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(15),
      itemCount: results.length,
      itemBuilder: (context, index) {
        return songCard(results[index]);
      },
    );
  }

  Widget songCard(Song song) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF191922),
        borderRadius: BorderRadius.circular(17),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: song.image.isNotEmpty
                ? Image.network(
                    song.image,
                    width: 58,
                    height: 58,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => artwork(),
                  )
                : artwork(),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  song.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  song.artist,
                  maxLines: 1,
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'معاينة موسيقية',
                  style: TextStyle(
                    color: Color(0xFFB18BFF),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => playSong(song),
            icon: const Icon(
              Icons.play_circle_fill_rounded,
              color: Color(0xFFB18BFF),
              size: 30,
            ),
          ),
          IconButton(
            onPressed: downloading
                ? null
                : () => downloadSong(song),
            icon: const Icon(
              Icons.download_rounded,
              color: Colors.white70,
            ),
          ),
        ],
      ),
    );
  }

  Widget artwork() {
    return Container(
      width: 58,
      height: 58,
      decoration: BoxDecoration(
        color: const Color(0xFF322444),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Icon(
        Icons.music_note_rounded,
        color: Color(0xFFB18BFF),
      ),
    );
  }

  Widget downloadsPage() {
    if (downloads.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.download_for_offline_rounded,
              size: 65,
              color: Colors.white24,
            ),
            SizedBox(height: 12),
            Text(
              'ما عندك تنزيلات حالياً',
              style: TextStyle(color: Colors.white60),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(15),
      itemCount: downloads.length,
      itemBuilder: (context, index) {
        final file = downloads[index];
        final name = file.path.split('/').last;

        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF191922),
            borderRadius: BorderRadius.circular(15),
          ),
          child: Row(
            children: [
              artwork(),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                onPressed: () => playDownloaded(file),
                icon: const Icon(Icons.play_arrow_rounded),
              ),
              IconButton(
                onPressed: () => deleteDownload(file),
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: Colors.redAccent,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget playerBar() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: const BoxDecoration(
        color: Color(0xFF20192D),
        border: Border(
          top: BorderSide(color: Colors.white12),
        ),
      ),
      child: Row(
        children: [
          artwork(),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  currentSong?.name ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  currentSong?.artist ?? '',
                  maxLines: 1,
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () {
              if (isPlaying) {
                player.pause();
              } else {
                player.play();
              }
            },
            icon: Icon(
              isPlaying
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded,
              size: 32,
            ),
          ),
          IconButton(
            onPressed: () async {
              await player.stop();
              if (!mounted) return;
              setState(() {
                currentSong = null;
                isPlaying = false;
              });
            },
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }
}