import 'api_client.dart';
import 'api_constants.dart';
import 'api_response.dart';

/// deal_requests.php. Actions: list, create (alias request), approve, reject.
///
/// * Super Admin  -> list returns every request of the company and can
///   approve / reject.
/// * Other roles  -> list returns only their own requests and they can create.
class DealRequestsApiService {
  DealRequestsApiService._();
  static Future<ApiResponse> call(String action, [Map<String, dynamic>? body]) =>
      ApiClient.instance.post(
        ApiEndpoints.dealRequests,
        action: action,
        body: body ?? {},
      );
}