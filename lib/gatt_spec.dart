import 'package:flutter_blue_plus/flutter_blue_plus.dart';

abstract final class WasteKmcGatt {
  static final Guid systemServiceUuid = Guid(
    '26ec4000-2e0e-47e1-9c57-c94f837ea11a',
  );
  static final Guid dryBinServiceUuid = Guid(
    '26ec1000-2e0e-47e1-9c57-c94f837ea11a',
  );
  static final Guid wetBinServiceUuid = Guid(
    '26ec2000-2e0e-47e1-9c57-c94f837ea11a',
  );
  static final Guid inspectionServiceUuid = Guid(
    '26ec3000-2e0e-47e1-9c57-c94f837ea11a',
  );
  static final Guid deviceInformationServiceUuid = Guid('180a');

  static final Guid dryWeightUuid = Guid(
    '26ec1001-2e0e-47e1-9c57-c94f837ea11a',
  );
  static final Guid drySensorStatusUuid = Guid(
    '26ec1002-2e0e-47e1-9c57-c94f837ea11a',
  );
  static final Guid dryTareUuid = Guid('26ec1003-2e0e-47e1-9c57-c94f837ea11a');
  static final Guid dryCalibrateUuid = Guid(
    '26ec1004-2e0e-47e1-9c57-c94f837ea11a',
  );
  static final Guid wetWeightUuid = Guid(
    '26ec2001-2e0e-47e1-9c57-c94f837ea11a',
  );
  static final Guid wetSensorStatusUuid = Guid(
    '26ec2002-2e0e-47e1-9c57-c94f837ea11a',
  );
  static final Guid wetTareUuid = Guid('26ec2003-2e0e-47e1-9c57-c94f837ea11a');
  static final Guid wetCalibrateUuid = Guid(
    '26ec2004-2e0e-47e1-9c57-c94f837ea11a',
  );
  static final Guid gasCompositionUuid = Guid(
    '26ec3001-2e0e-47e1-9c57-c94f837ea11a',
  );
  static final Guid mixAlertUuid = Guid('26ec3002-2e0e-47e1-9c57-c94f837ea11a');
  static final Guid sortDoneUuid = Guid('26ec3003-2e0e-47e1-9c57-c94f837ea11a');
  static final Guid deviceStatusUuid = Guid(
    '26ec4001-2e0e-47e1-9c57-c94f837ea11a',
  );

  static final Guid serialNumberUuid = Guid('2a25');
  static final Guid firmwareRevisionUuid = Guid('2a26');

  static const int requestedMtu = 247;
}
