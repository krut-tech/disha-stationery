typedef Labels = (String, String, String);
String local(String lang, Labels labels) => lang == 'gu'
    ? labels.$3
    : lang == 'hi'
    ? labels.$2
    : labels.$1;
const labels = <String, Labels>{
  'low': ('Low stock', 'कम स्टॉक', 'ઓછો સ્ટોક'),
  'orders': ('New orders', 'नए ऑर्डर', 'નવા ઓર્ડર'),
  'payment': ('Credit payment received', 'उधार की रकम मिली', 'ઉધારની રકમ મળી'),
  'due': (
    'Credit due today or overdue',
    'आज तक का बकाया',
    'આજ સુધીની બાકી રકમ',
  ),
  'login': (
    'New sign-in to your account',
    'आपके खाते में नया लॉगिन',
    'તમારા ખાતામાં નવું લૉગિન',
  ),
  'approval': ('Pending approvals', 'मंज़ूरी बाकी है', 'મંજૂરી બાકી છે'),
  'backup': ('Shop backup', 'दुकान का बैकअप', 'દુકાનનો બેકઅપ'),
  'sync': ('Pending sync', 'सिंक बाकी है', 'સિંક બાકી છે'),
  'summary': ("Yesterday’s sales", 'कल की बिक्री', 'ગઈ કાલનું વેચાણ'),
  'sale': ('Payment at checkout', 'बिल का भुगतान मिला', 'બિલની ચુકવણી મળી'),
  'stock': ('Stock added', 'स्टॉक जोड़ा गया', 'સ્ટોક ઉમેરાયો'),
};
const modules = {
  'low': 'stock',
  'stock': 'stock',
  'orders': 'orders',
  'payment': 'credit',
  'sale': 'billing',
  'due': 'credit',
  'summary': 'reports',
};
bool visibleAlert(String id, Map profile) {
  if (!labels.containsKey(id) || profile['challenge'] != null) return false;
  if (profile['role'] == 'owner') return true;
  return profile['role'] == 'staff' &&
      (id == 'login' ||
          id == 'sync' ||
          (modules.containsKey(id) &&
              (profile['features'] as List? ?? []).contains(modules[id])));
}

String alertBody(String id, Map data, String lang) {
  final n = data[id];
  String tr(Labels words) => local(lang, words);
  switch (id) {
    case 'sale':
    case 'payment':
    case 'summary':
      return '₹${(n as num).toStringAsFixed(2)}';
    case 'stock':
    case 'low':
      return tr(('Products: $n', 'उत्पाद: $n', 'ઉત્પાદનો: $n'));
    case 'orders':
      final count = tr(('Orders: $n', 'ऑर्डर: $n', 'ઓર્ડર: $n'));
      final total = data['orderTotal'];
      return total is num ? '$count · ₹${total.toStringAsFixed(2)}' : count;
    case 'due':
      return tr(('Customers: $n', 'ग्राहक: $n', 'ગ્રાહકો: $n'));
    case 'approval':
      return tr(('Requests: $n', 'अनुरोध: $n', 'વિનંતીઓ: $n'));
    case 'backup':
      return data['late'] == true
          ? tr((
              'Backup overdue. Check recovery.',
              'बैकअप में देरी है। जाँच करें।',
              'બેકઅપ મોડું છે. તપાસો.',
            ))
          : tr(('Snapshot saved', 'बैकअप सहेजा गया', 'બેકઅપ સાચવ્યું')) +
                ' · $n';
    case 'login':
      return tr((
        'Check your active sessions',
        'अपने सक्रिय सत्र जाँचें',
        'તમારા સક્રિય સત્રો તપાસો',
      ));
    default:
      return tr((
        'Open Sync to review',
        'सिंक की स्थिति जाँचें',
        'સિંકની સ્થિતિ તપાસો',
      ));
  }
}

// Events are deltas since the last successful fetch. State alerts repeat only
// after a change, or on a new shop day for reminders.
Set<String> changes(Map old, Map data) {
  final out = <String>{};
  for (final k in ['orders', 'stock', 'payment', 'sale', 'login']) {
    if ((data[k] ?? 0) > 0) out.add(k);
  }
  for (final k in ['low', 'due', 'approval']) {
    // Restocking and collections should not trigger a second warning just
    // because the number of outstanding problems has gone down.
    if ((data[k] ?? 0) > 0 &&
        ((data[k] as num) > ((old[k] ?? 0) as num) ||
            old['day'] != data['day'] ||
            (k == 'approval' && old['reviewAt'] != data['reviewAt'])))
      out.add(k);
  }
  if (data.containsKey('backup') &&
      (data['backup'] != old['backup'] || data['late'] != old['late']))
    out.add('backup');
  if (data.containsKey('summary') && old['summaryDay'] != data['day'])
    out.add('summary');
  return out;
}

Map<String, dynamic> checkpoint(Map data) => {
  for (final k in [
    'asOf',
    'day',
    'low',
    'due',
    'approval',
    'reviewAt',
    'backup',
    'late',
  ])
    if (data.containsKey(k)) k: data[k],
  if (data.containsKey('summary')) 'summaryDay': data['day'],
};

/// Add missed deltas, but always use today's snapshot for state reminders.
/// Only the category's own aggregate fields may enter retry storage.
Map<String,dynamic> retryAlert(String id, Map data, Map? previous) {
  num sum(String key) => ((data[key] ?? 0) as num) + ((previous?[key] ?? 0) as num);
  return {
    id: const {'orders','payment','sale','stock','login'}.contains(id) ? sum(id) : data[id],
    if (id=='orders') 'orderTotal':sum('orderTotal'),
    if (id=='backup') 'late':data['late'],
  };
}
