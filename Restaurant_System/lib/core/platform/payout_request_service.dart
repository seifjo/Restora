/// Restaurant owner payout request management.

library;



import 'package:isis_market/core/platform/supabase_cloud_helper.dart';



class PayoutRequestService {

  Future<List<Map<String, dynamic>>> fetchRequests({

    required String restaurantId,

    String? status,

  }) async {

    final rows = await cloudRpc(

      (client) => client.rpc('get_restaurant_payout_requests', params: {

        'p_restaurant_id': restaurantId,

        if (status != null) 'p_status': status,

      }),

    );

    return List<Map<String, dynamic>>.from(

      (rows as List).map((row) => Map<String, dynamic>.from(row as Map)),

    );

  }



  Future<void> processRequest({

    required String requestId,

    required String status,

    String? adminNotes,

  }) async {

    await cloudRpc(

      (client) => client.rpc('process_payout_request', params: {

        'p_request_id': requestId,

        'p_new_status': status,

        'p_admin_notes': adminNotes,

      }),

    );

  }

}


