import 'package:flutter/widgets.dart';

import '../services/app_state.dart';

/// Central catalog; English keys are the fallback until every screen is translated.
abstract final class AppStrings {
  static const bangla = {
    'Home': 'হোম',
    'Bills': 'বিল',
    'Packages': 'প্যাকেজ',
    'Support': 'সাপোর্ট',
    'Profile': 'প্রোফাইল',
    'Notifications': 'নোটিফিকেশন',
    'Offers': 'অফার',
    'Maintenance & Outage': 'রক্ষণাবেক্ষণ ও বিভ্রাট',
    'Service Requests': 'সার্ভিস অনুরোধ',
    'Refer & Earn': 'রেফার করুন',
    'Router & ONU': 'রাউটার ও ওএনইউ',
    'New Connection': 'নতুন সংযোগ',
    'Settings': 'সেটিংস',
    'Language': 'ভাষা',
    'Retry': 'আবার চেষ্টা করুন',
    'Submit': 'জমা দিন',
    'Cancel': 'বাতিল',
    'Save': 'সংরক্ষণ',
    'Loading': 'লোড হচ্ছে',
    'Service unavailable': 'সেবা এখন পাওয়া যাচ্ছে না',
    'No data available': 'কোনো তথ্য নেই',
    'Your ISP has not connected this service yet. Please try again later.':
        'আপনার আইএসপি এখনো এই সেবাটি সংযুক্ত করেনি। পরে আবার চেষ্টা করুন।',
    'Unable to load data. Please try again.':
        'তথ্য লোড করা যায়নি। আবার চেষ্টা করুন।',
    'Mark all as read': 'সব পড়া হয়েছে',
    'Contact Support': 'সাপোর্টে যোগাযোগ',
    'Connection Details': 'সংযোগের তথ্য',
    'Edit Profile': 'প্রোফাইল পরিবর্তন',
    'Change Password': 'পাসওয়ার্ড পরিবর্তন',
    'Notification Settings': 'নোটিফিকেশন সেটিংস',
    'Privacy Policy': 'গোপনীয়তা নীতি',
    'Terms & Conditions': 'শর্তাবলি',
    'About': 'সম্পর্কে',
    'Delete Account Request': 'অ্যাকাউন্ট মুছে ফেলার অনুরোধ',
  };
  static String text(BuildContext context, String key) =>
      AppScope.of(context).language == 'bn' ? (bangla[key] ?? key) : key;
}
