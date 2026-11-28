import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:meet_my_app_seller/core/config/env.dart';
import 'package:meet_my_app_seller/providers/auth_provider.dart';
import 'package:meet_my_app_seller/providers/seller_chat_provider.dart';
import 'package:meet_my_app_seller/providers/cart_provider.dart';
import 'package:meet_my_app_seller/providers/wishlist_provider.dart';
import 'package:meet_my_app_seller/providers/rfq_provider.dart';
import 'package:meet_my_app_seller/providers/notification_provider.dart';
import 'package:meet_my_app_seller/providers/order_provider.dart';
import 'package:meet_my_app_seller/providers/profile_provider.dart';
import 'package:meet_my_app_seller/providers/category_provider.dart';
import 'package:meet_my_app_seller/screens/auth/auth_gate.dart';
import 'package:meet_my_app_seller/theme/app_theme.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(AppTheme.statusBar);
  
  await Supabase.initialize(url: Env.supabaseUrl, anonKey: Env.supabaseAnonKey);

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProxyProvider<AuthProvider, SellerChatProvider>(
          create: (_) => SellerChatProvider(),
          update: (_, auth, chats) => chats!..setUser(auth.seller?.id),
        ),
        ChangeNotifierProvider(create: (_) => CartProvider()),
        ChangeNotifierProvider(create: (_) => WishlistProvider()),
        ChangeNotifierProvider(create: (_) => RFQProvider()),
        ChangeNotifierProxyProvider<AuthProvider, NotificationProvider>(
          create: (_) => NotificationProvider(),
          update: (_, auth, n) => n!..setUser(auth.seller?.id),
        ),
        ChangeNotifierProvider(create: (_) => OrderProvider()),
        ChangeNotifierProvider(create: (_) => ProfileProvider()),
        ChangeNotifierProvider(create: (_) => CategoryProvider()..load()),
      ],
      child: const MyApp(),
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: const AuthGate(),
    );
  }
}
