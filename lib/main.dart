// ignore_for_file: deprecated_member_use

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqflite/sqflite.dart';
import 'database.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // SQLite initialization for desktop platforms (Windows, Linux, macOS).
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }

  await DB.instance.database;
  runApp(const JournalApp());
}

const moods = ['😊 Радість', '😌 Спокій', '😐 Нейтрально', '😔 Сум', '😡 Злість'];

class JournalApp extends StatelessWidget {
  const JournalApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'My Journal',
    theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple), useMaterial3: true),
    home: const JournalHome(),
  );
}

class JournalHome extends StatefulWidget {
  const JournalHome({super.key});
  @override
  State<JournalHome> createState() => _JournalHomeState();
}

class _JournalHomeState extends State<JournalHome> {
  int page = 0;
  String search = '';
  String? mood;
  int? tag;
  bool favorites = false;
  List<Map<String, dynamic>> entries = [];
  List<Map<String, dynamic>> tags = [];

  @override
  void initState() { super.initState(); reload(); }

  Future<void> reload() async {
    final t = await DB.instance.getTags();
    final e = await DB.instance.getEntries(search: search, mood: mood, tagId: tag, favorites: favorites);
    if (mounted) setState(() { tags = t; entries = e; });
  }

  Future<void> edit([Map<String, dynamic>? entry]) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => EntryForm(entry: entry, tags: tags)));
    reload();
  }

  @override
  Widget build(BuildContext context) {
    final views = [timeline(), CalendarView(entries: entries), const StatsView(), TagsView(onChanged: reload)];
    return Scaffold(
      appBar: AppBar(title: Text(['Мій щоденник', 'Календар', 'Статистика', 'Теги'][page]),
        actions: page == 0 ? [IconButton(icon: Icon(favorites ? Icons.star : Icons.star_border),
          onPressed: () { favorites = !favorites; reload(); })] : null),
      body: views[page],
      floatingActionButton: page == 0 ? FloatingActionButton.extended(onPressed: () => edit(),
        icon: const Icon(Icons.add), label: const Text('Новий запис')) : null,
      bottomNavigationBar: NavigationBar(selectedIndex: page, onDestinationSelected: (v) => setState(() => page = v),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.book_outlined), label: 'Записи'),
          NavigationDestination(icon: Icon(Icons.calendar_month), label: 'Календар'),
          NavigationDestination(icon: Icon(Icons.insights), label: 'Статистика'),
          NavigationDestination(icon: Icon(Icons.sell_outlined), label: 'Теги'),
        ]),
    );
  }

  Widget timeline() => Column(children: [
    Padding(padding: const EdgeInsets.all(12), child: TextField(
      decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Пошук за заголовком або текстом', border: OutlineInputBorder()),
      onChanged: (v) { search = v; reload(); })),
    SizedBox(height: 48, child: ListView(scrollDirection: Axis.horizontal, children: [
      Padding(padding: const EdgeInsets.all(4), child: ChoiceChip(label: const Text('Усі'), selected: mood == null,
        onSelected: (_) { mood = null; reload(); })),
      ...moods.map((m) => Padding(padding: const EdgeInsets.all(4), child: ChoiceChip(label: Text(m), selected: mood == m,
        onSelected: (_) { mood = mood == m ? null : m; reload(); }))),
    ])),
    if (tags.isNotEmpty) SizedBox(height: 45, child: ListView(scrollDirection: Axis.horizontal, children: [
      Padding(padding: const EdgeInsets.all(4), child: FilterChip(label: const Text('Усі теги'), selected: tag == null,
        onSelected: (_) { tag = null; reload(); })),
      ...tags.map((t) => Padding(padding: const EdgeInsets.all(4), child: FilterChip(label: Text(t['name']),
        selected: tag == t['id'], onSelected: (_) { tag = tag == t['id'] ? null : t['id'] as int; reload(); }))),
    ])),
    Expanded(child: entries.isEmpty ? const Center(child: Text('Записів поки немає. Натисніть «Новий запис».')) :
      ListView.builder(padding: const EdgeInsets.all(12), itemCount: entries.length, itemBuilder: (_, i) {
        final e = entries[i];
        final entryTags = (e['tags'] as List).cast<Map<String, dynamic>>();
        return Card(child: ListTile(
          onTap: () => edit(e),
          title: Text(e['title'], style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${e['mood']} • ${prettyDate(e['created_at'])}'),
            Text(e['content'], maxLines: 3, overflow: TextOverflow.ellipsis),
            Wrap(spacing: 4, children: entryTags.map((t) => Chip(label: Text(t['name']))).toList()),
            Text('Слів: ${e['word_count']}'),
          ]),
          trailing: IconButton(icon: Icon(e['is_favorite'] == 1 ? Icons.star : Icons.star_border, color: Colors.amber),
            onPressed: () async { await DB.instance.toggleFavorite(e['id']); reload(); }),
        ));
      })),
  ]);
}

String prettyDate(String value) {
  final d = DateTime.tryParse(value)?.toLocal() ?? DateTime.now();
  return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
}

class EntryForm extends StatefulWidget {
  final Map<String, dynamic>? entry;
  final List<Map<String, dynamic>> tags;
  const EntryForm({super.key, this.entry, required this.tags});
  @override
  State<EntryForm> createState() => _EntryFormState();
}
class _EntryFormState extends State<EntryForm> {
  late final TextEditingController title;
  late final TextEditingController content;
  String mood = moods.first;
  bool favorite = false;
  final Set<int> selected = {};
  @override
  void initState() {
    super.initState();
    title = TextEditingController(text: widget.entry?['title'] ?? '');
    content = TextEditingController(text: widget.entry?['content'] ?? '');
    mood = widget.entry?['mood'] ?? moods.first;
    favorite = (widget.entry?['is_favorite'] ?? 0) == 1;
    if (widget.entry != null) for (final t in widget.entry!['tags']) { selected.add(t['id']); }
  }
  @override
  void dispose() { title.dispose(); content.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final count = content.text.trim().isEmpty ? 0 : content.text.trim().split(RegExp(r'\s+')).length;
    return Scaffold(appBar: AppBar(title: Text(widget.entry == null ? 'Новий запис' : 'Редагувати запис')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: title, decoration: const InputDecoration(labelText: 'Заголовок', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: content, minLines: 7, maxLines: 12, onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: 'Текст запису', alignLabelWithHint: true, border: OutlineInputBorder())),
        Text('Кількість слів: $count'),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(initialValue: mood, decoration: const InputDecoration(labelText: 'Настрій'),
          items: moods.map((m) => DropdownMenuItem(value: m, child: Text(m))).toList(),
          onChanged: (v) => setState(() => mood = v ?? moods.first)),
        const SizedBox(height: 12),
        const Text('Теги', style: TextStyle(fontWeight: FontWeight.bold)),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: widget.tags.map((t) => FilterChip(
            label: Text(t['name'] as String),
            selected: selected.contains(t['id']),
            onSelected: (v) => setState(() {
              final id = t['id'] as int;
              if (v) {
                selected.add(id);
              } else {
                selected.remove(id);
              }
            }),
          )).toList(),
        ),
        SwitchListTile(title: const Text('Обране'), value: favorite, onChanged: (v) => setState(() => favorite = v)),
        FilledButton.icon(onPressed: save, icon: const Icon(Icons.save), label: const Text('Зберегти')),
        if (widget.entry != null) TextButton.icon(onPressed: remove, icon: const Icon(Icons.delete), label: const Text('Видалити')),
      ]));
  }

  Future<void> save() async {
    if (title.text.trim().isEmpty || content.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Заповніть заголовок і текст')));
      return;
    }
    await DB.instance.saveEntry(id: widget.entry?['id'], title: title.text.trim(), content: content.text.trim(),
      mood: mood, tagIds: selected.toList(), favorite: favorite);
    if (mounted) Navigator.pop(context);
  }
  Future<void> remove() async { await DB.instance.deleteEntry(widget.entry!['id']); if (mounted) Navigator.pop(context); }
}

class CalendarView extends StatelessWidget {
  final List<Map<String, dynamic>> entries;
  const CalendarView({super.key, required this.entries});
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final count = DateTime(now.year, now.month + 1, 0).day;
    final offset = DateTime(now.year, now.month, 1).weekday - 1;
    final dayMoods = <int, String>{};
    for (final e in entries) {
      final d = DateTime.tryParse(e['created_at'])?.toLocal();
      if (d != null && d.year == now.year && d.month == now.month) dayMoods[d.day] = e['mood'].toString().split(' ').first;
    }
    return Column(children: [
      Padding(padding: const EdgeInsets.all(16), child: Text('${now.month.toString().padLeft(2, '0')}.${now.year}',
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold))),
      Row(children: ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Нд']
          .map((s) => Expanded(child: Center(child: Text(s)))).toList()),
      Expanded(child: GridView.builder(padding: const EdgeInsets.all(12),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 7, mainAxisSpacing: 6, crossAxisSpacing: 6),
        itemCount: offset + count, itemBuilder: (_, i) {
          if (i < offset) return const SizedBox();
          final day = i - offset + 1;
          return Container(decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text('$day'), if (dayMoods.containsKey(day)) Text(dayMoods[day]!, style: const TextStyle(fontSize: 18)),
            ]));
        })),
      const Padding(padding: EdgeInsets.all(12), child: Text('Позначки показують настрій запису за день.')),
    ]);
  }
}

class StatsView extends StatefulWidget {
  const StatsView({super.key});
  @override
  State<StatsView> createState() => _StatsViewState();
}
class _StatsViewState extends State<StatsView> {
  Map<String, dynamic>? stats;
  @override
  void initState() { super.initState(); load(); }
  Future<void> load() async { final s = await DB.instance.statistics(); if (mounted) setState(() => stats = s); }
  @override
  Widget build(BuildContext context) {
    if (stats == null) return const Center(child: CircularProgressIndicator());
    final moodRows = (stats!['moods'] as List).cast<Map<String, dynamic>>();
    final tagRows = (stats!['tags'] as List).cast<Map<String, dynamic>>();
    final monthlyRows = (stats!['monthly'] as List).cast<Map<String, dynamic>>();
    return RefreshIndicator(onRefresh: load, child: ListView(padding: const EdgeInsets.all(16), children: [
      Card(child: ListTile(leading: const Icon(Icons.menu_book), title: const Text('Усього записів'), trailing: Text('${stats!['total']}'))),
      Card(child: ListTile(leading: const Icon(Icons.local_fire_department), title: const Text('Writing streak'), trailing: Text('${stats!['streak']} дн.'))),
      const Padding(padding: EdgeInsets.all(8), child: Text('Розподіл настроїв', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
      ...moodRows.map((r) => ListTile(title: Text(r['mood']), trailing: Text('${r['count']}'))),
      const Padding(padding: EdgeInsets.all(8), child: Text('Записи за місяцями', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
      ...monthlyRows.map((r) => ListTile(title: Text(r['month']), trailing: Text('${r['count']}'))),
      const Padding(padding: EdgeInsets.all(8), child: Text('Найуживаніші теги', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
      ...tagRows.map((r) => ListTile(title: Text(r['name']), trailing: Text('${r['usage_count']} використань'))),
    ]));
  }
}

class TagsView extends StatefulWidget {
  final Future<void> Function() onChanged;
  const TagsView({super.key, required this.onChanged});
  @override
  State<TagsView> createState() => _TagsViewState();
}
class _TagsViewState extends State<TagsView> {
  List<Map<String, dynamic>> tags = [];
  @override
  void initState() { super.initState(); load(); }
  Future<void> load() async { final t = await DB.instance.getTags(); if (mounted) setState(() => tags = t); }
  Future<void> add() async {
    final c = TextEditingController();
    final name = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Новий тег'), content: TextField(controller: c, decoration: const InputDecoration(hintText: 'Назва')),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Скасувати')),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Додати'))]));
    if (name != null && name.isNotEmpty) { await DB.instance.addTag(name); await load(); await widget.onChanged(); }
  }
  @override
  Widget build(BuildContext context) => Scaffold(backgroundColor: Colors.transparent,
    body: tags.isEmpty ? const Center(child: Text('Тегів поки немає')) : ListView(children: tags.map((t) => Card(child: ListTile(
      leading: const Icon(Icons.label), title: Text(t['name']), subtitle: Text('Використань: ${t['usage_count']}'),
      trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () async {
        await DB.instance.deleteTag(t['id']); await load(); await widget.onChanged();
      }),
    ))).toList()),
    floatingActionButton: FloatingActionButton(onPressed: add, child: const Icon(Icons.add)));
}
