import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import 'dart:convert';
import 'package:url_launcher/url_launcher.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter_timezone/flutter_timezone.dart';

import 'notification_service_mobile.dart'
    if (dart.library.js_interop) 'notification_service_web.dart';

Future<void> _configureLocalTimeZone() async {
  tz.initializeTimeZones();
  try {
    final currentTimeZone = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(currentTimeZone.identifier));
  } catch (e) {
    debugPrint('로컬 타임존 설정 실패, 기본값(Asia/Seoul) 사용: $e');
    tz.setLocalLocation(tz.getLocation('Asia/Seoul'));
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await _configureLocalTimeZone();

  await initNotifications();
  await checkAndShowBirthdayNotifications();

  runApp(const MyApp());
}

Future<void> checkAndShowBirthdayNotifications() async {
  try {
    final String response =
        await rootBundle.loadString('assets/data/members.json');
    final List<dynamic> data = json.decode(response);

    final DateTime now = DateTime.now();

    for (final item in data) {
      final member = IdolMember.fromJson(item as Map<String, dynamic>);
      if (now.month == member.birthMonth && now.day == member.birthDay) {
        await fireNotification(member.name);
      }
    }
  } catch (e) {
    debugPrint('데이터 불러오기 실패: $e');
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DotLive*',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      home: const MyHomePage(title: 'DotLive*'),
    );
  }
}

class IdolMember {
  final String name;
  final int birthMonth;
  final int birthDay;
  final String image;
  final String body;

  IdolMember({
    required this.name,
    required this.birthMonth,
    required this.birthDay,
    required this.image,
    required this.body,
  });

  factory IdolMember.fromJson(Map<String, dynamic> json) {
    return IdolMember(
      name: json['name'],
      birthMonth: json['month'],
      birthDay: json['day'],
      image: json['image'],
      body: json['body'] ?? '${json['name']}의 생일을 축하해 주세요! 🎉',
    );
  }
}

class MyHomePage extends StatefulWidget {
  final String title;
  const MyHomePage({super.key, required this.title});

  @override
  State<MyHomePage> createState() => _MyHomePageState();
}

class _MyHomePageState extends State<MyHomePage> {
  final List<String> birthWeekday = ['월', '화', '수', '목', '금', '토', '일'];

  List<IdolMember> nijidongList = [];
  bool isLoading = true;
  String? errorMessage;

  PageController? _pageController;
  final ValueNotifier<int> _currentPageNotifier = ValueNotifier<int>(0);
  final ValueNotifier<DateTime> _currentTimeNotifier =
  ValueNotifier<DateTime>(DateTime.now());
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _loadMembersData();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pageController?.dispose();
    _currentPageNotifier.dispose();
    _currentTimeNotifier.dispose();
    super.dispose();
  }

  Future<void> _loadMembersData() async {
    try {
      final String jsonString =
          await rootBundle.loadString('assets/data/members.json');
      if (!mounted) return;

      final List<dynamic> jsonData = jsonDecode(jsonString);

      nijidongList =
          jsonData.map((data) => IdolMember.fromJson(data)).toList();

      final int nearestIndex = _getNearestBirthdayIndex();
      _pageController?.dispose();
      _pageController = PageController(initialPage: nearestIndex);
      _currentPageNotifier.value = nearestIndex;

      setState(() {
        isLoading = false;
        errorMessage = null;
      });

      _startTimer();
      _scheduleBirthdayNotifications();
    } catch (e) {
      debugPrint('데이터를 불러오는데 실패했습니다: $e');
      if (!mounted) return;
      setState(() {
        isLoading = false;
        errorMessage = '데이터를 불러오는데 실패했습니다.';
      });
    }
  }

  DateTime _getNextBirthday(IdolMember member, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    var nextBirthday = DateTime(now.year, member.birthMonth, member.birthDay);
    if (nextBirthday.isBefore(today)) {
      nextBirthday =
          DateTime(now.year + 1, member.birthMonth, member.birthDay);
    }
    return nextBirthday;
  }

  int _getNearestBirthdayIndex() {
    if (nijidongList.isEmpty) return 0;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    int nearestIndex = 0;
    Duration? minDuration;

    for (int i = 0; i < nijidongList.length; i++) {
      final member = nijidongList[i];
      final nextBirthday = _getNextBirthday(member, now);
      final difference = nextBirthday.difference(today);

      if (minDuration == null || difference < minDuration) {
        minDuration = difference;
        nearestIndex = i;
      }
    }
    return nearestIndex;
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      _currentTimeNotifier.value = DateTime.now();
    });
  }

  String _getDDayString(IdolMember member, DateTime now) {
    if (now.month == member.birthMonth && now.day == member.birthDay) {
      return '생일이에요!\n축하합니다!';
    }

    final nextBirthday = _getNextBirthday(member, now);
    final remaining = nextBirthday.difference(now);

    final int diffDay = remaining.inDays;
    final int diffHour = remaining.inHours % 24;
    final int diffMinute = remaining.inMinutes % 60;
    final int diffSecond = remaining.inSeconds % 60;

    return '$diffDay일 ${diffHour.toString().padLeft(2, '0')}:${diffMinute.toString().padLeft(2, '0')}:${diffSecond.toString().padLeft(2, '0')}';
  }

  Future<void> _scheduleBirthdayNotifications() async {
    for (int i = 0; i < nijidongList.length; i++) {
      final member = nijidongList[i];
      final now = tz.TZDateTime.now(tz.local);

      var scheduledDate = tz.TZDateTime(
          tz.local, now.year, member.birthMonth, member.birthDay, 0, 0);

      if (scheduledDate.isBefore(now)) {
        scheduledDate = tz.TZDateTime(
            tz.local, now.year + 1, member.birthMonth, member.birthDay, 0, 0);
      }

      // ✨ 변경된 부분: JSON에서 파싱해 온 body와 image 변수를 바로 넣습니다.
      await scheduleNotification(
        id: i,
        title: '생일 축하해, ${member.name}!🎂', // 타이틀도 원하시면 JSON으로 뺄 수 있어요!
        body: member.body,        // members.json에서 가져온 고유 텍스트
        imagePath: member.image,  // members.json에서 가져온 이미지 경로
        scheduledDate: scheduledDate,
      );
    }
  }

  Widget _buildCircleIndicator() {
    return ValueListenableBuilder<int>(
      valueListenable: _currentPageNotifier,
      builder: (context, currentPage, child) {
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(nijidongList.length + 1, (index) {
            bool isSelected = currentPage == index;
            return AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              margin: const EdgeInsets.symmetric(horizontal: 4.0),
              width: isSelected ? 12.0 : 8.0,
              height: isSelected ? 12.0 : 8.0,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isSelected ? Colors.redAccent : Colors.white70,
              ),
            );
          }),
        );
      },
    );
  }

  Widget _buildProfilePage() {
    return Container(
      color: const Color.fromARGB(255, 23, 63, 123),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          const Text(
            'tomriddle7',
            style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 45),
          ),
          InkWell(
            onTap: () async {
              final url = Uri.parse('https://x.com/tomriddle7');
              if (await canLaunchUrl(url)) {
                await launchUrl(url, mode: LaunchMode.externalApplication);
              }
            },
            child: const Text(
              '@tomriddle7',
              style: TextStyle(
                  color: Colors.lightBlueAccent,
                  fontWeight: FontWeight.w700,
                  fontSize: 32),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Scaffold(
        backgroundColor: Colors.lightBlueAccent,
        body: Center(
          child: CircularProgressIndicator(color: Colors.white),
        ),
      );
    }

    if (errorMessage != null || _pageController == null) {
      return Scaffold(
        backgroundColor: Colors.lightBlueAccent,
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text(
                errorMessage ?? '데이터를 불러오는데 실패했습니다.',
                style: const TextStyle(color: Colors.white, fontSize: 18),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () {
                  setState(() {
                    isLoading = true;
                    errorMessage = null;
                  });
                  _loadMembersData();
                },
                child: const Text('다시 시도'),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.lightBlueAccent,
      body: Stack(
        children: <Widget>[
          PageView.builder(
            controller: _pageController,
            itemCount: nijidongList.length + 1,
            onPageChanged: (int index) {
              _currentPageNotifier.value = index;
            },
            itemBuilder: (context, index) {
              if (index == nijidongList.length) {
                return _buildProfilePage();
              }

              final member = nijidongList[index];

              return Stack(
                alignment: Alignment.center,
                fit: StackFit.expand,
                children: <Widget>[
                  Image.asset(
                    member.image,
                    fit: BoxFit.cover,
                    color: const Color.fromRGBO(255, 255, 255, 0.5),
                    colorBlendMode: BlendMode.modulate,
                  ),
                  ValueListenableBuilder<DateTime>(
                    valueListenable: _currentTimeNotifier,
                    builder: (context, now, child) {
                      final nextBirthday = _getNextBirthday(member, now);
                      final weekdayStr = birthWeekday[nextBirthday.weekday - 1];

                      return Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              Image.asset(member.image),
                              Text(
                                '${member.birthMonth}월\n${member.birthDay}일\n($weekdayStr)',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 45),
                              ),
                            ],
                          ),
                          const SizedBox(height: 20.0),
                          Text(
                            _getDDayString(member, now),
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 48),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              );
            },
          ),
          Positioned(
            bottom: 50.0,
            left: 0,
            right: 0,
            child: _buildCircleIndicator(),
          ),
        ],
      ),
    );
  }
}
