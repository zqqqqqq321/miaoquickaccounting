import 'package:flutter/material.dart';
import '../models/ledger_models.dart';

class CategoryVisual {
  final IconData icon;
  final Color color;

  const CategoryVisual(this.icon, this.color);
}

class CategoryIconOption {
  final String key;
  final String label;
  final IconData icon;
  final String defaultColorHex;

  const CategoryIconOption({
    required this.key,
    required this.label,
    required this.icon,
    required this.defaultColorHex,
  });
}

const List<String> categoryColorHexes = [
  '#E89A1C',
  '#F26C57',
  '#2BB69B',
  '#3F98B6',
  '#4B8DF8',
  '#6C7AE0',
  '#8B6CE8',
  '#D66B92',
  '#7D8B68',
  '#6E7582',
];

const List<CategoryIconOption> categoryIconOptions = [
  CategoryIconOption(key: 'restaurant', label: '餐饮', icon: Icons.restaurant_rounded, defaultColorHex: '#E89A1C'),
  CategoryIconOption(key: 'coffee', label: '咖啡奶茶', icon: Icons.local_cafe_rounded, defaultColorHex: '#C28A5B'),
  CategoryIconOption(key: 'cake', label: '零食甜品', icon: Icons.cake_rounded, defaultColorHex: '#D66B92'),
  CategoryIconOption(key: 'local_bar', label: '聚餐酒水', icon: Icons.local_bar_rounded, defaultColorHex: '#8B6CE8'),
  CategoryIconOption(key: 'grocery', label: '买菜生鲜', icon: Icons.local_grocery_store_rounded, defaultColorHex: '#2E9E77'),
  CategoryIconOption(key: 'shopping_bag', label: '购物日用', icon: Icons.shopping_bag_rounded, defaultColorHex: '#3F98B6'),
  CategoryIconOption(key: 'checkroom', label: '服饰穿搭', icon: Icons.checkroom_rounded, defaultColorHex: '#C4735B'),
  CategoryIconOption(key: 'face', label: '美妆护肤', icon: Icons.face_retouching_natural_rounded, defaultColorHex: '#D66B92'),
  CategoryIconOption(key: 'home', label: '房租居家', icon: Icons.home_rounded, defaultColorHex: '#7D8B68'),
  CategoryIconOption(key: 'utilities', label: '水电燃气', icon: Icons.water_drop_rounded, defaultColorHex: '#3F98B6'),
  CategoryIconOption(key: 'car', label: '交通打车', icon: Icons.directions_car_rounded, defaultColorHex: '#2E9E77'),
  CategoryIconOption(key: 'subway', label: '地铁公交', icon: Icons.directions_subway_rounded, defaultColorHex: '#4B8DF8'),
  CategoryIconOption(key: 'flight', label: '旅行机酒', icon: Icons.flight_takeoff_rounded, defaultColorHex: '#3D8FA6'),
  CategoryIconOption(key: 'phone', label: '通讯话费', icon: Icons.phone_iphone_rounded, defaultColorHex: '#4B8DF8'),
  CategoryIconOption(key: 'laptop', label: '数码软件', icon: Icons.laptop_mac_rounded, defaultColorHex: '#5A73C4'),
  CategoryIconOption(key: 'sports_esports', label: '游戏娱乐', icon: Icons.sports_esports_rounded, defaultColorHex: '#6C7AE0'),
  CategoryIconOption(key: 'movie', label: '电影影音', icon: Icons.movie_rounded, defaultColorHex: '#8B6CE8'),
  CategoryIconOption(key: 'music', label: '音乐演出', icon: Icons.music_note_rounded, defaultColorHex: '#E07A5F'),
  CategoryIconOption(key: 'fitness', label: '健身运动', icon: Icons.fitness_center_rounded, defaultColorHex: '#E07A5F'),
  CategoryIconOption(key: 'pets', label: '宠物', icon: Icons.pets_rounded, defaultColorHex: '#D9822B'),
  CategoryIconOption(key: 'medical', label: '医疗保健', icon: Icons.medical_services_rounded, defaultColorHex: '#D9536F'),
  CategoryIconOption(key: 'school', label: '学习教育', icon: Icons.school_rounded, defaultColorHex: '#4B8D7A'),
  CategoryIconOption(key: 'book', label: '书籍阅读', icon: Icons.menu_book_rounded, defaultColorHex: '#4B8D7A'),
  CategoryIconOption(key: 'child_care', label: '亲子母婴', icon: Icons.child_care_rounded, defaultColorHex: '#E89A1C'),
  CategoryIconOption(key: 'gift', label: '礼物红包', icon: Icons.card_giftcard_rounded, defaultColorHex: '#E26D5C'),
  CategoryIconOption(key: 'favorite', label: '亲友社交', icon: Icons.favorite_rounded, defaultColorHex: '#E86B8A'),
  CategoryIconOption(key: 'umbrella', label: '保险保障', icon: Icons.umbrella_rounded, defaultColorHex: '#5C7AEA'),
  CategoryIconOption(key: 'work', label: '办公工作', icon: Icons.work_outline_rounded, defaultColorHex: '#64748B'),
  CategoryIconOption(key: 'wallet', label: '工资薪水', icon: Icons.account_balance_wallet_rounded, defaultColorHex: '#2BB69B'),
  CategoryIconOption(key: 'trophy', label: '奖金绩效', icon: Icons.emoji_events_rounded, defaultColorHex: '#E89A1C'),
  CategoryIconOption(key: 'trending_up', label: '投资理财', icon: Icons.show_chart_rounded, defaultColorHex: '#C95A6B'),
  CategoryIconOption(key: 'currency_exchange', label: '换汇外汇', icon: Icons.currency_exchange_rounded, defaultColorHex: '#5C7AEA'),
  CategoryIconOption(key: 'bolt', label: '副业兼职', icon: Icons.bolt_rounded, defaultColorHex: '#8B6CE8'),
  CategoryIconOption(key: 'receipt_long', label: '报销退款', icon: Icons.receipt_long_rounded, defaultColorHex: '#3F98B6'),
  CategoryIconOption(key: 'savings', label: '储蓄存钱', icon: Icons.savings_rounded, defaultColorHex: '#2BB69B'),
  CategoryIconOption(key: 'star', label: '其他收藏', icon: Icons.star_rounded, defaultColorHex: '#6E7582'),
];

const Map<String, String> _legacyIconAliases = {
  'utensils': 'restaurant',
  'shopping-bag': 'shopping_bag',
  'gamepad': 'sports_esports',
  'heart-pulse': 'medical',
  'graduation-cap': 'school',
  'plane': 'flight',
  'shirt': 'checkroom',
  'award': 'trophy',
  'trending-up': 'trending_up',
};

final Map<String, CategoryIconOption> _iconOptionByKey = {
  for (final opt in categoryIconOptions) opt.key: opt,
};

/// Resolves a stored icon key (including legacy seeded keys) to a catalog option.
/// Legacy generic defaults ('tag', 'receipt') return null so keyword matching
/// can still infer an icon until the user picks one explicitly.
CategoryIconOption? findCategoryIconOption(String? iconKey) {
  if (iconKey == null || iconKey.isEmpty) return null;
  final trimmed = iconKey.trim();
  if (trimmed == 'tag' || trimmed == 'receipt') return null;
  final canonical = _legacyIconAliases[trimmed] ?? trimmed;
  return _iconOptionByKey[canonical];
}

/// Returns the best matching catalog key for a category (used to pre-select
/// the icon library grid when editing an existing category).
String resolveIconKeyForCategory(CategoryModel cat) {
  final direct = findCategoryIconOption(cat.icon);
  if (direct != null) return direct.key;
  final inferred = _inferOptionByName(cat.name);
  if (inferred != null) return inferred.key;
  return cat.type == CategoryType.income ? 'wallet' : 'star';
}

CategoryIconOption? _inferOptionByName(String categoryName) {
  final name = categoryName.trim();
  if (_matchesAny(name, ['咖啡', '奶茶', '饮品', '茶'])) {
    return _iconOptionByKey['coffee'];
  }
  if (_matchesAny(name, ['零食', '甜品', '蛋糕', '水果'])) {
    return _iconOptionByKey['cake'];
  }
  if (_matchesAny(name, ['酒', '酒吧', '夜宵'])) {
    return _iconOptionByKey['local_bar'];
  }
  if (_matchesAny(name, ['买菜', '生鲜', '超市'])) {
    return _iconOptionByKey['grocery'];
  }
  if (_matchesAny(name, ['餐', '饭', '食', '吃', '外卖', '早餐', '午餐', '晚餐'])) {
    return _iconOptionByKey['restaurant'];
  }
  if (_matchesAny(name, ['地铁', '公交', '高铁', '火车'])) {
    return _iconOptionByKey['subway'];
  }
  if (_matchesAny(name, ['交通', '打车', '出行', '油', '车'])) {
    return _iconOptionByKey['car'];
  }
  if (_matchesAny(name, ['日用', '购物', '百货'])) {
    return _iconOptionByKey['shopping_bag'];
  }
  if (_matchesAny(name, ['服饰', '衣', '鞋', '包', '穿搭'])) {
    return _iconOptionByKey['checkroom'];
  }
  if (_matchesAny(name, ['护肤', '美妆', '美容', '理发', '洗护', '化妆'])) {
    return _iconOptionByKey['face'];
  }
  if (_matchesAny(name, ['水电', '燃气', '电费', '水费'])) {
    return _iconOptionByKey['utilities'];
  }
  if (_matchesAny(name, ['住', '房', '租', '物业', '居家', '家具', '家电'])) {
    return _iconOptionByKey['home'];
  }
  if (_matchesAny(name, ['电脑', '数码', '电子', '软件', '会员'])) {
    return _iconOptionByKey['laptop'];
  }
  if (_matchesAny(name, ['话费', '网费', '通讯', '手机'])) {
    return _iconOptionByKey['phone'];
  }
  if (_matchesAny(name, ['健身', '运动', '球', '游泳', '瑜伽', '跑步'])) {
    return _iconOptionByKey['fitness'];
  }
  if (_matchesAny(name, ['猫', '狗', '宠物'])) {
    return _iconOptionByKey['pets'];
  }
  if (_matchesAny(name, ['电影', '影音'])) {
    return _iconOptionByKey['movie'];
  }
  if (_matchesAny(name, ['音乐', '演出', 'ktv', 'KTV'])) {
    return _iconOptionByKey['music'];
  }
  if (_matchesAny(name, ['娱乐', '游戏', '书影音', '玩'])) {
    return _iconOptionByKey['sports_esports'];
  }
  if (_matchesAny(name, ['旅游', '旅行', '机票', '酒店', '度假', '签证'])) {
    return _iconOptionByKey['flight'];
  }
  if (_matchesAny(name, ['书', '阅读'])) {
    return _iconOptionByKey['book'];
  }
  if (_matchesAny(name, ['学习', '教育', '课程', '考试', '学费', '培训'])) {
    return _iconOptionByKey['school'];
  }
  if (_matchesAny(name, ['保险'])) {
    return _iconOptionByKey['umbrella'];
  }
  if (_matchesAny(name, ['医疗', '医', '药', '体检', '保健', '看病'])) {
    return _iconOptionByKey['medical'];
  }
  if (_matchesAny(name, ['母婴', '孩子', '宝宝', '亲子'])) {
    return _iconOptionByKey['child_care'];
  }
  if (_matchesAny(name, ['人情', '礼物', '红包', '礼金', '社交', '请客', '孝敬'])) {
    return _iconOptionByKey['gift'];
  }
  if (_matchesAny(name, ['投资', '理财', '基金', '股票', '收益', '利息', '分红'])) {
    return _iconOptionByKey['trending_up'];
  }
  if (_matchesAny(name, ['换汇', '外汇', '汇款', '转账'])) {
    return _iconOptionByKey['currency_exchange'];
  }
  if (_matchesAny(name, ['迁徙', '搬家', '工作', '办公'])) {
    return _iconOptionByKey['work'];
  }
  if (_matchesAny(name, ['工资', '薪资', '月薪', '薪水'])) {
    return _iconOptionByKey['wallet'];
  }
  if (_matchesAny(name, ['奖金', '绩效', '年终', '补贴', '津贴'])) {
    return _iconOptionByKey['trophy'];
  }
  if (_matchesAny(name, ['报销', '退款', '返现', '退税'])) {
    return _iconOptionByKey['receipt_long'];
  }
  if (_matchesAny(name, ['兼职', '副业', '外快'])) {
    return _iconOptionByKey['bolt'];
  }
  if (_matchesAny(name, ['Leo', 'leo', '家人', '爸妈', '伴侣', '对象'])) {
    return _iconOptionByKey['favorite'];
  }
  if (_matchesAny(name, ['其他', '杂项', '一般'])) {
    return _iconOptionByKey['star'];
  }
  return null;
}

CategoryVisual resolveCategoryVisual(
  String categoryName, {
  CategoryType type = CategoryType.expense,
  String? colorHex,
  String? iconKey,
}) {
  // 1. Honor explicit icon selected from the icon library (or legacy seeded keys)
  final explicit = findCategoryIconOption(iconKey);
  if (explicit != null) {
    final resolvedColor = (colorHex != null && colorHex.trim().isNotEmpty)
        ? Color(parseHexColor(colorHex))
        : Color(parseHexColor(explicit.defaultColorHex));
    return CategoryVisual(explicit.icon, resolvedColor);
  }

  // 2. Fall back to smart keyword inference for legacy custom categories
  final inferred = _inferOptionByName(categoryName);
  if (inferred != null) {
    return CategoryVisual(
      inferred.icon,
      Color(parseHexColor(inferred.defaultColorHex)),
    );
  }

  // 3. Final fallback
  final fallbackColor = (colorHex != null && colorHex.isNotEmpty)
      ? Color(parseHexColor(colorHex))
      : (type == CategoryType.income
          ? const Color(0xFF2BB69B)
          : const Color(0xFFF26C57));
  return CategoryVisual(
    type == CategoryType.income
        ? Icons.savings_rounded
        : Icons.local_offer_rounded,
    fallbackColor,
  );
}

/// Resolves a category's visual using the live [categories] list so custom icons
/// chosen in Settings appear consistently across 记账页 / 报表页 / 搜索页 / 模板.
CategoryVisual resolveCategoryVisualFromList(
  List<CategoryModel> categories, {
  String? categoryId,
  required String categoryName,
  required CategoryType type,
}) {
  CategoryModel? matched;
  if (categoryId != null && categoryId.isNotEmpty) {
    for (final c in categories) {
      if (c.id == categoryId) {
        matched = c;
        break;
      }
    }
  }
  if (matched == null) {
    for (final c in categories) {
      if (c.type == type && c.name == categoryName) {
        matched = c;
        break;
      }
    }
  }
  return resolveCategoryVisual(
    categoryName,
    type: type,
    colorHex: matched?.color,
    iconKey: matched?.icon,
  );
}

bool _matchesAny(String source, List<String> keywords) {
  for (final k in keywords) {
    if (source.contains(k)) return true;
  }
  return false;
}
