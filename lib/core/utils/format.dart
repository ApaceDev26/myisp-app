String money(num amount) =>
    '৳ ${amount.toStringAsFixed(amount % 1 == 0 ? 0 : 2)}';
String dateLabel(DateTime d) =>
    '${d.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]} ${d.year}';
