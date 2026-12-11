import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

class DB {
  DB._();
  static final DB instance = DB._();
  static Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final path = await getDatabasesPath();
    _db = await openDatabase(join(path, 'journal.db'), version: 1,
      onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE journal_entries (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL, content TEXT NOT NULL, mood TEXT NOT NULL,
            created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
            is_favorite INTEGER NOT NULL DEFAULT 0, word_count INTEGER NOT NULL DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE TABLE tags (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL UNIQUE, color TEXT NOT NULL DEFAULT '#6750A4',
            created_at TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE entry_tags (
            entry_id INTEGER NOT NULL, tag_id INTEGER NOT NULL,
            PRIMARY KEY(entry_id, tag_id),
            FOREIGN KEY(entry_id) REFERENCES journal_entries(id) ON DELETE CASCADE,
            FOREIGN KEY(tag_id) REFERENCES tags(id) ON DELETE CASCADE
          )
        ''');
        await db.execute('CREATE INDEX idx_entries_created_at ON journal_entries(created_at)');
        await db.execute('CREATE INDEX idx_entries_mood ON journal_entries(mood)');
        await db.execute('CREATE INDEX idx_tags_name ON tags(name)');
        final now = DateTime.now().toIso8601String();
        for (final t in [['Навчання','#6750A4'],['Особисте','#2196F3'],['Ідеї','#009688'],['Робота','#E67E22']]) {
          await db.insert('tags', {'name':t[0], 'color':t[1], 'created_at':now});
        }
      });
    return _db!;
  }

  int wordCount(String text) => text.trim().isEmpty ? 0 : text.trim().split(RegExp(r'\s+')).length;

  Future<void> saveEntry({int? id, required String title, required String content,
    required String mood, required List<int> tagIds, required bool favorite}) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();
    await db.transaction((txn) async {
      final values = <String, Object?>{'title':title, 'content':content, 'mood':mood,
        'updated_at':now, 'is_favorite':favorite ? 1 : 0, 'word_count':wordCount(content)};
      int entryId;
      if (id == null) {
        values['created_at'] = now;
        entryId = await txn.insert('journal_entries', values);
      } else {
        entryId = id;
        await txn.update('journal_entries', values, where:'id = ?', whereArgs:[id]);
        await txn.delete('entry_tags', where:'entry_id = ?', whereArgs:[id]);
      }
      for (final tagId in tagIds) {
        await txn.insert('entry_tags', {'entry_id':entryId, 'tag_id':tagId});
      }
    });
  }

  Future<List<Map<String, dynamic>>> getEntries({String search='', String? mood,
    int? tagId, bool favorites=false}) async {
    final db = await database;
    final conditions = <String>[];
    final args = <Object?>[];
    if (search.trim().isNotEmpty) {
      conditions.add('(e.title LIKE ? OR e.content LIKE ?)');
      args.addAll(['%${search.trim()}%', '%${search.trim()}%']);
    }
    if (mood != null) { conditions.add('e.mood = ?'); args.add(mood); }
    if (favorites) conditions.add('e.is_favorite = 1');
    if (tagId != null) {
      conditions.add('EXISTS (SELECT 1 FROM entry_tags x WHERE x.entry_id=e.id AND x.tag_id=?)');
      args.add(tagId);
    }
    final rows = await db.rawQuery('''
      SELECT e.*, t.id AS tag_id, t.name AS tag_name, t.color AS tag_color
      FROM journal_entries e
      LEFT JOIN entry_tags et ON et.entry_id = e.id
      LEFT JOIN tags t ON t.id = et.tag_id
      ${conditions.isEmpty ? '' : 'WHERE ${conditions.join(' AND ')}'}
      ORDER BY e.created_at DESC, t.name
    ''', args);

    final grouped = <int, Map<String, dynamic>>{};
    for (final row in rows) {
      final entryId = row['id'] as int;
      final entry = grouped.putIfAbsent(entryId, () => {
        'id': row['id'],
        'title': row['title'],
        'content': row['content'],
        'mood': row['mood'],
        'created_at': row['created_at'],
        'updated_at': row['updated_at'],
        'is_favorite': row['is_favorite'],
        'word_count': row['word_count'],
        'tags': <Map<String, dynamic>>[],
      });
      if (row['tag_id'] != null) {
        (entry['tags'] as List<Map<String, dynamic>>).add({
          'id': row['tag_id'],
          'name': row['tag_name'],
          'color': row['tag_color'],
        });
      }
    }
    return grouped.values.toList();
  }

  Future<void> deleteEntry(int id) async {
    final db = await database;
    await db.delete('journal_entries', where:'id=?', whereArgs:[id]);
  }
  Future<void> toggleFavorite(int id) async {
    final db = await database;
    await db.rawUpdate('UPDATE journal_entries SET is_favorite=1-is_favorite, updated_at=? WHERE id=?',
      [DateTime.now().toIso8601String(), id]);
  }
  Future<List<Map<String, dynamic>>> getTags() async {
    final db = await database;
    return db.rawQuery('''
      SELECT t.*, COUNT(et.entry_id) AS usage_count FROM tags t
      LEFT JOIN entry_tags et ON et.tag_id=t.id GROUP BY t.id ORDER BY t.name
    ''');
  }
  Future<void> addTag(String name) async {
    final db = await database;
    await db.insert('tags', {'name':name, 'color':'#6750A4', 'created_at':DateTime.now().toIso8601String()},
      conflictAlgorithm:ConflictAlgorithm.ignore);
  }
  Future<void> deleteTag(int id) async {
    final db = await database;
    await db.delete('tags', where:'id=?', whereArgs:[id]);
  }
  Future<Map<String, dynamic>> statistics() async {
    final db = await database;
    final total = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM journal_entries')) ?? 0;
    final moods = await db.rawQuery('SELECT mood, COUNT(*) AS count FROM journal_entries GROUP BY mood ORDER BY count DESC');
    final monthly = await db.rawQuery('''
      SELECT strftime('%Y-%m', created_at) AS month, COUNT(*) AS count
      FROM journal_entries GROUP BY strftime('%Y-%m', created_at)
      ORDER BY month DESC LIMIT 12
    ''');
    final tags = await db.rawQuery('''
      SELECT t.name, COUNT(et.entry_id) AS usage_count FROM tags t
      INNER JOIN entry_tags et ON et.tag_id=t.id GROUP BY t.id ORDER BY usage_count DESC LIMIT 5
    ''');
    final days = await db.rawQuery('SELECT DISTINCT date(created_at) AS day FROM journal_entries ORDER BY day DESC');
    final set = days.map((r) => r['day'] as String).toSet();
    var streak = 0;
    var d = DateTime.now();
    String key(DateTime x) => '${x.year.toString().padLeft(4,'0')}-${x.month.toString().padLeft(2,'0')}-${x.day.toString().padLeft(2,'0')}';
    if (!set.contains(key(d))) d = d.subtract(const Duration(days:1));
    while (set.contains(key(d))) { streak++; d = d.subtract(const Duration(days:1)); }
    return {'total':total, 'moods':moods, 'monthly':monthly, 'tags':tags, 'streak':streak};
  }
}
