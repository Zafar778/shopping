// lib/main.dart
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:google_fonts/google_fonts.dart';
import 'package:lottie/lottie.dart';
import "package:badges/badges.dart" as badges;

/// ---------------- Model ----------------
class Product {
  final int id;
  final String title;
  final String description;
  final double price;
  final String image;
  final String category;
  bool isFavorite;

  Product({
    required this.id,
    required this.title,
    required this.description,
    required this.price,
    required this.image,
    required this.category,
    this.isFavorite = false,
  });

  factory Product.fromJson(Map<String, dynamic> j) {
    return Product(
      id: j['id'],
      title: j['title'],
      description: j['description'],
      price: (j['price'] as num).toDouble(),
      image: j['image'],
      category: j['category'] ?? 'others',
    );
  }
}

/// ---------------- Providers ----------------
class ProductProvider extends ChangeNotifier {
  List<Product> _products = [];
  String _search = '';
  List<String> _categories = [];
  String _activeCategory = 'All';
  bool _loading = false;

  List<Product> get products => [..._products];
  List<Product> get filteredProducts {
    var list = _products.where((p) {
      final titleMatch = p.title.toLowerCase().contains(_search.toLowerCase());
      final catMatch = _activeCategory == 'All' ? true : p.category == _activeCategory;
      return titleMatch && catMatch;
    }).toList();
    return list;
  }

  List<String> get categories => _categories;
  String get activeCategory => _activeCategory;
  bool get loading => _loading;

  // Initialize: fetch from fakestoreapi
  Future<void> fetchAndLoad() async {
    _loading = true;
    notifyListeners();
    try {
      final res = await http.get(Uri.parse('https://fakestoreapi.com/products'));
      if (res.statusCode == 200) {
        final List data = json.decode(res.body);
        _products = data.map((e) => Product.fromJson(e)).toList();
        // normalize categories
        final cats = _products.map((p) => p.category).toSet().toList();
        _categories = ['All'] + cats;
        await loadFavoritesFromPrefs();
      } else {
        // fallback: create mock (if API fails)
        _products = _makeMockProducts();
        _categories = ['All'] + _products.map((p) => p.category).toSet().toList();
      }
    } catch (e) {
      _products = _makeMockProducts();
      _categories = ['All'] + _products.map((p) => p.category).toSet().toList();
    }
    _loading = false;
    notifyListeners();
  }

  List<Product> _makeMockProducts() {
    return List.generate(6, (i) {
      return Product(
        id: i + 100,
        title: 'Choco #${i + 1}',
        description: 'Delicious chocolate #${i + 1}',
        price: 5.0 + i,
        image: 'https://picsum.photos/seed/choco${i+1}/600/400',
        category: i % 2 == 0 ? 'chocolate' : 'sweets',
      );
    });
  }

  void search(String q) {
    _search = q;
    notifyListeners();
  }

  void setCategory(String cat) {
    _activeCategory = cat;
    notifyListeners();
  }

  // favorites persistence
  Future<void> loadFavoritesFromPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final favs = prefs.getStringList('favorites') ?? [];
    for (var p in _products) {
      p.isFavorite = favs.contains(p.id.toString());
    }
    notifyListeners();
  }

  Future<void> toggleFavorite(int id) async {
    final idx = _products.indexWhere((p) => p.id == id);
    if (idx == -1) return;
    _products[idx].isFavorite = !_products[idx].isFavorite;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    final favs = _products.where((p) => p.isFavorite).map((e) => e.id.toString()).toList();
    await prefs.setStringList('favorites', favs);
  }

  Product findById(int id) => _products.firstWhere((p) => p.id == id);
}

class CartProvider extends ChangeNotifier {
  final Map<int, int> _items = {}; // productId -> qty

  Map<int, int> get items => {..._items};

  void add(int productId) {
    _items.update(productId, (v) => v + 1, ifAbsent: () => 1);
    notifyListeners();
  }

  void removeOne(int productId) {
    if (!_items.containsKey(productId)) return;
    if (_items[productId]! > 1) {
      _items[productId] = _items[productId]! - 1;
    } else {
      _items.remove(productId);
    }
    notifyListeners();
  }

  void removeAll(int productId) {
    _items.remove(productId);
    notifyListeners();
  }

  void clear() {
    _items.clear();
    notifyListeners();
  }

  int totalItems() => _items.values.fold(0, (a, b) => a + b);

  double totalAmount(ProductProvider prodProv) {
    double sum = 0;
    _items.forEach((id, qty) {
      final p = prodProv.products.firstWhere((e) => e.id == id, orElse: () => Product(id: id, title: 'Unknown', description: '', price: 0, image: 'https://picsum.photos/200', category: 'others'));
      sum += p.price * qty;
    });
    return sum;
  }
}

class AuthProvider extends ChangeNotifier {
  String? _email;
  bool get loggedIn => _email != null;
  String? get email => _email;

  Future<void> loadFromPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final em = prefs.getString('user_email');
    _email = em;
    notifyListeners();
  }

  Future<void> login(String email, String password) async {
    // For demo: accept any email/password, save to prefs
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('user_email', email);
    _email = email;
    notifyListeners();
  }

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('user_email');
    _email = null;
    notifyListeners();
  }
}

class OrdersProvider extends ChangeNotifier {
  // Simple local orders list, persisted
  List<Map<String, dynamic>> _orders = [];

  List<Map<String, dynamic>> get orders => [..._orders];

  Future<void> loadFromPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('orders');
    if (raw != null) {
      _orders = List<Map<String, dynamic>>.from(json.decode(raw));
    }
    notifyListeners();
  }

  Future<void> addOrder(Map<String, dynamic> order) async {
    _orders.insert(0, order);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('orders', json.encode(_orders));
    notifyListeners();
  }
}

class ThemeProvider extends ChangeNotifier {
  bool _dark = false;
  bool get isDark => _dark;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _dark = prefs.getBool('isDark') ?? false;
    notifyListeners();
  }

  Future<void> toggle() async {
    _dark = !_dark;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('isDark', _dark);
    notifyListeners();
  }
}

/// ---------------- App Start ----------------
void main() {
  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => ProductProvider()..fetchAndLoad()),
      ChangeNotifierProvider(create: (_) => CartProvider()),
      ChangeNotifierProvider(create: (_) => AuthProvider()..loadFromPrefs()),
      ChangeNotifierProvider(create: (_) => OrdersProvider()..loadFromPrefs()),
      ChangeNotifierProvider(create: (_) => ThemeProvider()..load()),
    ],
    child: const PiksDeksFullApp(),
  ));
}

class PiksDeksFullApp extends StatelessWidget {
  const PiksDeksFullApp({super.key});

  @override
  Widget build(BuildContext context) {
    final themeProv = context.watch<ThemeProvider>();
    return MaterialApp(
      title: 'PiksDeks Full',
      debugShowCheckedModeBanner: false,
      theme:ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.blue,
          brightness: Brightness.dark, // 👈 bu yerda moslashtir
        ),
        useMaterial3: true,
      ),

        home: const RootScreen(),
    );
  }
}

/// ---------------- Root with Bottom Navigation ----------------
class RootScreen extends StatefulWidget {
  const RootScreen({super.key});
  @override
  State<RootScreen> createState() => _RootScreenState();
}

class _RootScreenState extends State<RootScreen> {
  int _index = 0;
  final _pages = [
    const HomeScreen(),
    const FavoritesScreen(),
    const OrdersScreen(),
    const ProfileScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartProvider>();
    return Scaffold(
      body: _pages[_index],
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _index,
        onTap: (i) => setState(() => _index = i),
        items: [
          const BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Home'),
          const BottomNavigationBarItem(icon: Icon(Icons.favorite), label: 'Favorites'),
          BottomNavigationBarItem(icon: const Icon(Icons.receipt_long), label: 'Orders'),
          BottomNavigationBarItem(
            icon: badges.Badge(
              badgeContent: Text('${cart.totalItems()}', style: const TextStyle(color: Colors.white, fontSize: 10)),
              showBadge: cart.totalItems() > 0,
              child: const Icon(Icons.person),
            ),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}

/// ---------------- Home Screen (with Search, Categories, Grid) ----------------
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}
class _HomeScreenState extends State<HomeScreen> {
  final _searchCtrl = TextEditingController();
  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final prodProv = context.watch<ProductProvider>();
    final cartProv = context.watch<CartProvider>();
    final auth = context.watch<AuthProvider>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('PiksDeks — Shokolad'),
        actions: [
          IconButton(
            icon: const Icon(Icons.search),
            onPressed: () {
              // focus to bottom search
              showModalBottomSheet(context: context, builder: (_) {
                return Padding(
                  padding: const EdgeInsets.all(12.0),
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search products'),
                    onChanged: (v) => prodProv.search(v),
                  ),
                );
              });
            },
          ),
          IconButton(
            icon: const Icon(Icons.shopping_bag_outlined),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CartScreen())),
          ),
          IconButton(
            icon: Icon(auth.loggedIn ? Icons.logout : Icons.login),
            onPressed: () {
              if (auth.loggedIn) {
                auth.logout();
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Logged out')));
              } else {
                Navigator.push(context, MaterialPageRoute(builder: (_) => const AuthScreen()));
              }
            },
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(110),
          child: Column(
            children: [
              // Categories as chips
              SizedBox(
                height: 36,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  scrollDirection: Axis.horizontal,
                  itemBuilder: (ctx, i) {
                    final cat = prodProv.categories.length > i ? prodProv.categories[i] : 'All';
                    final active = prodProv.activeCategory == cat;
                    return ChoiceChip(
                      label: Text(cat),
                      selected: active,
                      onSelected: (_) => prodProv.setCategory(cat),
                    );
                  },
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemCount: prodProv.categories.length,
                ),
              ),
              // Search input
              Padding(
                padding: const EdgeInsets.all(8.0),
                child: TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    hintText: 'Search chocolates...',
                    prefixIcon: const Icon(Icons.search),
                    filled: true,
                    fillColor: Theme.of(context).cardColor,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                  onChanged: (v) => prodProv.search(v),
                ),
              ),
            ],
          ),
        ),
      ),
      body: prodProv.loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
        onRefresh: () => prodProv.fetchAndLoad(),
        child: GridView.builder(
          padding: const EdgeInsets.all(12),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, childAspectRatio: 0.68, crossAxisSpacing: 12, mainAxisSpacing: 12),
          itemCount: prodProv.filteredProducts.length,
          itemBuilder: (ctx, i) {
            final p = prodProv.filteredProducts[i];
            return ProductCardWidget(product: p);
          },
        ),
      ),
      floatingActionButton: FloatingActionButton(
        child: const Icon(Icons.shopping_cart_checkout),
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CheckoutScreen())),
      ),
    );
  }
}

/// ---------------- Product Card Widget ----------------
class ProductCardWidget extends StatelessWidget {
  final Product product;
  const ProductCardWidget({super.key, required this.product});
  @override
  Widget build(BuildContext context) {
    final prodProv = context.read<ProductProvider>();
    final cartProv = context.read<CartProvider>();
    return GestureDetector(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ProductDetailScreen(productId: product.id))),
      child: Card(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        elevation: 6,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Hero(
              tag: 'product_${product.id}',
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                child: AspectRatio(aspectRatio: 4/3, child: Image.network(product.image, fit: BoxFit.cover, errorBuilder: (_,__,___) => Image.network('https://picsum.photos/seed/${product.id}/600/400', fit: BoxFit.cover))),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: Text(product.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8.0),
              child: Text('\$${product.price.toStringAsFixed(2)}', style: const TextStyle(color: Colors.brown)),
            ),
            const Spacer(),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  icon: Icon(product.isFavorite ? Icons.favorite : Icons.favorite_border, color: Colors.red),
                  onPressed: () => prodProv.toggleFavorite(product.id),
                ),
                IconButton(
                  icon: const Icon(Icons.add_shopping_cart),
                  onPressed: () {
                    cartProv.add(product.id);
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Added ${product.title} to cart')));
                  },
                ),
              ],
            )
          ],
        ),
      ),
    );
  }
}

/// ---------------- Product Detail ----------------
class ProductDetailScreen extends StatelessWidget {
  final int productId;
  const ProductDetailScreen({super.key, required this.productId});
  @override
  Widget build(BuildContext context) {
    final prodProv = context.watch<ProductProvider>();
    final cartProv = context.read<CartProvider>();
    final p = prodProv.findById(productId);
    // make small carousel using same image + picsum seeds
    final imgs = [
      p.image,
      'https://picsum.photos/seed/${p.id}a/800/500',
      'https://picsum.photos/seed/${p.id}b/800/500',
    ];
    return Scaffold(
      appBar: AppBar(title: Text(p.title)),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Hero(tag: 'product_${p.id}', child: Image.network(imgs[0], height: 240, fit: BoxFit.cover, errorBuilder: (_,__,___) => Image.network('https://picsum.photos/seed/${p.id}/800/500', fit: BoxFit.cover))),
          const SizedBox(height: 12),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(p.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), child: Text('\$${p.price.toStringAsFixed(2)}', style: const TextStyle(fontSize: 18, color: Colors.brown))),
          Padding(padding: const EdgeInsets.all(12), child: Text(p.description)),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(child: ElevatedButton.icon(onPressed: () {
                  cartProv.add(p.id);
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Added to cart')));
                }, icon: const Icon(Icons.add_shopping_cart), label: const Text('Add to Cart'))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// ---------------- Cart Screen (qty control) ----------------
class CartScreen extends StatelessWidget {
  const CartScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartProvider>();
    final prodProv = context.watch<ProductProvider>();
    final entries = cart.items.entries.toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Your Cart')),
      body: entries.isEmpty
          ? const Center(child: Text('Cart is empty'))
          : Column(
        children: [
          Expanded(
            child: ListView.builder(
              itemCount: entries.length,
              itemBuilder: (ctx, i) {
                final pid = entries[i].key;
                final qty = entries[i].value;
                final p = prodProv.findById(pid);
                return ListTile(
                  leading: Image.network(p.image, width: 60, errorBuilder: (_,__,___) => Image.network('https://picsum.photos/seed/${p.id}/80/80')),
                  title: Text(p.title),
                  subtitle: Text('Price: \$${p.price.toStringAsFixed(2)}'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(onPressed: () => cart.removeOne(pid), icon: const Icon(Icons.remove)),
                      Text('$qty'),
                      IconButton(onPressed: () => cart.add(pid), icon: const Icon(Icons.add)),
                      IconButton(onPressed: () => cart.removeAll(pid), icon: const Icon(Icons.delete, color: Colors.red)),
                    ],
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Text('Total: \$${cart.totalAmount(prodProv).toStringAsFixed(2)}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                ElevatedButton(
                  onPressed: () {
                    Navigator.push(context, MaterialPageRoute(builder: (_) => const CheckoutScreen()));
                  },
                  child: const Text('Proceed to Checkout'),
                )
              ],
            ),
          )
        ],
      ),
    );
  }
}

/// ---------------- Checkout Screen (form + mock payment) ----------------
class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key});
  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}
class _CheckoutScreenState extends State<CheckoutScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();
  bool _isProcessing = false;

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _placeOrder() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isProcessing = true);
    await Future.delayed(const Duration(seconds: 2)); // mock processing
    final cartProv = context.read<CartProvider>();
    final prodProv = context.read<ProductProvider>();
    final ordersProv = context.read<OrdersProvider>();

    final order = {
      'id': DateTime.now().millisecondsSinceEpoch,
      'name': _name.text,
      'address': _address.text,
      'phone': _phone.text,
      'items': cartProv.items,
      'total': cartProv.totalAmount(prodProv),
      'date': DateTime.now().toIso8601String(),
    };
    await ordersProv.addOrder(order);
    cartProv.clear();
    setState(() => _isProcessing = false);

    // show success Lottie
    if (mounted) {
      await showDialog(context: context, builder: (_) {
        return AlertDialog(
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Lottie.network('https://assets10.lottiefiles.com/packages/lf20_jcikwtux.json', height: 120),
            const SizedBox(height: 8),
            const Text('Order placed successfully!', textAlign: TextAlign.center),
          ]),
        );
      });
      Navigator.of(context).popUntil((route) => route.isFirst); // go to home
    }
  }

  @override
  Widget build(BuildContext context) {
    final cartProv = context.watch<CartProvider>();
    final prodProv = context.watch<ProductProvider>();
    return Scaffold(
      appBar: AppBar(title: const Text('Checkout')),
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: cartProv.items.isEmpty
            ? const Center(child: Text('Cart empty'))
            : SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              children: [
                Text('Total: \$${cartProv.totalAmount(prodProv).toStringAsFixed(2)}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                TextFormField(controller: _name, decoration: const InputDecoration(labelText: 'Full name'), validator: (v) => v == null || v.isEmpty ? 'Required' : null),
                const SizedBox(height: 8),
                TextFormField(controller: _address, decoration: const InputDecoration(labelText: 'Address'), validator: (v) => v == null || v.isEmpty ? 'Required' : null),
                const SizedBox(height: 8),
                TextFormField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone'), validator: (v) => v == null || v.isEmpty ? 'Required' : null),
                const SizedBox(height: 16),
                _isProcessing ? const CircularProgressIndicator() : ElevatedButton(onPressed: _placeOrder, child: const Text('Place Order')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// ---------------- Favorites Screen ----------------
class FavoritesScreen extends StatelessWidget {
  const FavoritesScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final prodProv = context.watch<ProductProvider>();
    final favs = prodProv.products.where((p) => p.isFavorite).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Favorites')),
      body: favs.isEmpty
          ? const Center(child: Text('No favorites yet'))
          : ListView.builder(
        itemCount: favs.length,
        itemBuilder: (ctx, i) {
          final p = favs[i];
          return ListTile(
            leading: Image.network(p.image, width: 60, errorBuilder: (_,__,___) => Image.network('https://picsum.photos/seed/${p.id}/60/60')),
            title: Text(p.title),
            subtitle: Text('\$${p.price.toStringAsFixed(2)}'),
            trailing: IconButton(icon: const Icon(Icons.add_shopping_cart), onPressed: () => context.read<CartProvider>().add(p.id)),
          );
        },
      ),
    );
  }
}

/// ---------------- Orders Screen ----------------
class OrdersScreen extends StatelessWidget {
  const OrdersScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final orders = context.watch<OrdersProvider>().orders;
    return Scaffold(
      appBar: AppBar(title: const Text('Orders')),
      body: orders.isEmpty
          ? const Center(child: Text('No orders yet'))
          : ListView.builder(
        itemCount: orders.length,
        itemBuilder: (ctx, i) {
          final o = orders[i];
          return ListTile(
            title: Text('Order #${o['id']} - \$${(o['total'] as num).toStringAsFixed(2)}'),
            subtitle: Text('Date: ${o['date']}'),
            onTap: () {
              showDialog(context: context, builder: (_) {
                return AlertDialog(
                  title: Text('Order #${o['id']}'),
                  content: Text('Name: ${o['name']}\nAddress: ${o['address']}\nPhone: ${o['phone']}\nItems: ${o['items'].toString()}'),
                  actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
                );
              });
            },
          );
        },
      ),
    );
  }
}

/// ---------------- Profile Screen (Auth + Settings) ----------------
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final theme = context.watch<ThemeProvider>();
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('User:', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(auth.loggedIn ? auth.email! : 'Not logged in'),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => auth.loggedIn ? auth.logout() : Navigator.push(context, MaterialPageRoute(builder: (_) => const AuthScreen())),
              child: Text(auth.loggedIn ? 'Logout' : 'Login / Signup'),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                const Text('Dark Mode'),
                Switch(value: theme.isDark, onChanged: (_) => theme.toggle()),
              ],
            ),
            const SizedBox(height: 24),
            ElevatedButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FavoritesScreen())), child: const Text('View Favorites')),
            const SizedBox(height: 8),
            ElevatedButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const OrdersScreen())), child: const Text('View Orders')),
          ],
        ),
      ),
    );
  }
}

/// ---------------- Auth Screen (simple local auth) ----------------
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}
class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _pass = TextEditingController();
  bool _loading = false;

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _doLogin() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);
    await Future.delayed(const Duration(seconds: 1));
    await context.read<AuthProvider>().login(_email.text.trim(), _pass.text);
    setState(() => _loading = false);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Logged in')));
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Login / Signup')),
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: Form(
          key: _formKey,
          child: Column(children: [
            TextFormField(controller: _email, decoration: const InputDecoration(labelText: 'Email'), validator: (v) => v != null && v.contains('@') ? null : 'Invalid'),
            const SizedBox(height: 8),
            TextFormField(controller: _pass, decoration: const InputDecoration(labelText: 'Password'), obscureText: true, validator: (v) => v != null && v.length >= 4 ? null : 'Min 4 chars'),
            const SizedBox(height: 12),
            _loading ? const CircularProgressIndicator() : ElevatedButton(onPressed: _doLogin, child: const Text('Login / Signup')),
          ]),
        ),
      ),
    );
  }
}
