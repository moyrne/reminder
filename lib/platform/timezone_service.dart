import 'dart:async';

import 'package:flutter/services.dart';
import 'package:timezone/timezone.dart' as tz;

bool _timeZoneDatabaseLoaded = false;

Future<tz.Location> loadDeviceTimeZone(ReminderSchedulerTzLookup lookup) async {
  await ensureTimeZoneDatabaseLoaded();
  String name;
  try {
    name = await lookup();
  } on Object {
    name = '';
  }
  final location = resolveTimeZoneLocation(name);
  tz.setLocalLocation(location);
  return location;
}

Future<void> ensureTimeZoneDatabaseLoaded() async {
  if (_timeZoneDatabaseLoaded) return;
  final data = await rootBundle.load('assets/timezone_data.tzf');
  tz.initializeDatabase(data.buffer.asUint8List());
  _timeZoneDatabaseLoaded = true;
}

tz.Location resolveTimeZoneLocation(String rawName) {
  final name = rawName.trim();
  final direct = tz.timeZoneDatabase.locations[name];
  if (direct != null) return direct;

  const aliases = <String, String>{
    'PRC': 'Asia/Shanghai',
    'CST-8': 'Asia/Shanghai',
    'GMT': 'UTC',
    'GMT+0': 'UTC',
    'UTC+0': 'UTC',
    'Etc/UTC': 'UTC',
    'US/Eastern': 'America/New_York',
    'US/Central': 'America/Chicago',
    'US/Pacific': 'America/Los_Angeles',
    'Asia/Calcutta': 'Asia/Kolkata',
  };
  final alias = aliases[name];
  if (alias != null && tz.timeZoneDatabase.locations[alias] != null) {
    return tz.getLocation(alias);
  }
  return tz.UTC;
}

typedef ReminderSchedulerTzLookup = Future<String> Function();
