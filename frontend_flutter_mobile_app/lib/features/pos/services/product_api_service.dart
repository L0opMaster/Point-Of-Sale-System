import 'package:dio/dio.dart';
import '../models/product.dart';

class ProductApiService {
  final String baseUrl;
  ProductApiService({required this.baseUrl});

  Future<List<Product>> fetchProducts() async {
    final response = await Dio().get<List<dynamic>>('$baseUrl/products');
    if (response.statusCode == 200 && response.data != null) {
      return response.data!
          .map((json) => Product.fromJson(json as Map<String, dynamic>))
          .toList();
    } else {
      throw Exception('Failed to load products');
    }
  }
}
