/// دليل الباقات كما يراه صاحب البقالة في التطبيق: الاسم والحدود والمميزات — **بلا أسعار**
/// (الأسعار في `app.plan_prices` للوحة الإدارة فقط). الحدود الافتراضية هنا تطابق `app.plans`
/// (migration 17)، و[PlanCatalog.withServerLimits] يعتمد قيم الخادم متى توفّر الاتصال.
class PlanInfo {
  final String code;
  final String nameAr;
  final String tagline;
  final bool isCloud;

  /// null = بلا حد
  final int? branches;
  final int? users;
  final int? devices;
  final List<String> features;

  const PlanInfo({
    required this.code,
    required this.nameAr,
    required this.tagline,
    required this.isCloud,
    required this.branches,
    required this.users,
    required this.devices,
    required this.features,
  });

  PlanInfo copyWithLimits({int? branches, int? users, int? devices, String? nameAr}) => PlanInfo(
        code: code,
        nameAr: nameAr ?? this.nameAr,
        tagline: tagline,
        isCloud: isCloud,
        branches: branches,
        users: users,
        devices: devices,
        features: features,
      );

  /// «فرع واحد» / «3 فروع» / «فروع بلا حد»
  String get branchesLabel => _count(branches, 'فرع واحد', 'فرعان', 'فروع', 'فروع بلا حد');
  String get usersLabel => _count(users, 'مستخدم واحد', 'مستخدمان', 'مستخدمين', 'مستخدمون بلا حد');
  String get devicesLabel => _count(devices, 'جهاز واحد', 'جهازان', 'أجهزة', 'أجهزة بلا حد');

  static String _count(int? n, String one, String two, String many, String unlimited) {
    if (n == null) return unlimited;
    if (n == 1) return one;
    if (n == 2) return two;
    return '$n $many';
  }
}

class PlanCatalog {
  /// الباقات المعروضة للشراء بالترتيب (التجربة ليست للشراء)
  static const List<PlanInfo> plans = [
    PlanInfo(
      code: 'local',
      nameAr: 'آجِل جوال',
      tagline: 'دفتر ديون كامل على جوالك بدون إنترنت',
      isCloud: false,
      branches: 1,
      users: 1,
      devices: 1,
      features: [
        'يعمل بدون إنترنت أبداً — بياناتك على جوالك فقط',
        'نسخة احتياطية مشفّرة يومياً، وGoogle Drive إن أردت',
        'نقل الاشتراك لجوال جديد مرتين في السنة',
        'رابط كشف الحساب للزبائن كإضافة',
        'الترقية لاحقاً لباقة سحابية ويُخصم ما بقي من اشتراكك',
      ],
    ),
    PlanInfo(
      code: 'cloud',
      nameAr: 'سحابة',
      tagline: 'بياناتك محفوظة في السحابة، وتعمل بدون إنترنت وتتزامن',
      isCloud: true,
      branches: 1,
      users: 2,
      devices: 2,
      features: [
        'تعمل بدون إنترنت وتتزامن تلقائياً عند الاتصال',
        'لا تضيع بياناتك إذا ضاع الجوال',
        'رابط كشف الحساب للزبائن مشمول',
        'صفحة ويب تفتح منها دفترك من الكمبيوتر',
        'حساب لموظف واحد بجانبك',
      ],
    ),
    PlanInfo(
      code: 'business',
      nameAr: 'تجاري',
      tagline: 'لأكثر من فرع وفريق عمل',
      isCloud: true,
      branches: 3,
      users: 5,
      devices: 5,
      features: [
        'كل مميزات «سحابة»',
        'الزبون واحد في كل الفروع، ورصيده لكل فرع وإجمالي',
        'تقارير لكل فرع',
        'تنبيهات الأمان ومتابعة أجهزة الموظفين',
      ],
    ),
    PlanInfo(
      code: 'enterprise',
      nameAr: 'مؤسسات',
      tagline: 'بلا حدود للسلاسل والبقالات الكبيرة',
      isCloud: true,
      branches: null,
      users: null,
      devices: null,
      features: [
        'كل مميزات «تجاري»',
        'فروع ومستخدمون وأجهزة بلا حد',
      ],
    ),
  ];

  static PlanInfo? of(String? code) {
    for (final p in plans) {
      if (p.code == code) return p;
    }
    return null;
  }

  /// يعتمد حدود الخادم (صفوف `app.plans`: code, name_ar, branches_included, users_limit, devices_limit)
  /// ويُبقي المميزات من هنا. الباقة غير الموجودة في صفوف الخادم تبقى بقيمها الافتراضية.
  static List<PlanInfo> withServerLimits(List<Map<String, dynamic>> rows) {
    final byCode = {for (final r in rows) r['code'] as String: r};
    return [
      for (final p in plans)
        if (byCode[p.code] case final r?)
          p.copyWithLimits(
            nameAr: p.code == 'local' ? p.nameAr : (r['name_ar'] as String? ?? p.nameAr),
            branches: (r['branches_included'] as num?)?.toInt(),
            users: (r['users_limit'] as num?)?.toInt(),
            devices: (r['devices_limit'] as num?)?.toInt(),
          )
        else
          p,
    ];
  }

  /// الباقات التي تُعرض لبقالة على [currentCode]: البقالة السحابية لا ترجع للمحلية
  static List<PlanInfo> offeredFor(String? currentCode, {required bool isCloudStore, List<PlanInfo>? from}) =>
      [for (final p in from ?? plans) if (!(isCloudStore && !p.isCloud)) p];
}
