import 'package:flutter/material.dart';

/// 図面上に自動表示する「水道メーター№・電気メーター№」の情報ボックス。
///
/// 表紙情報で入力した値をそのまま反映し、ユーザーが指定した1箇所
/// (DrawingPdf.meterInfoPage / meterInfoDx / meterInfoDy)に表示する。
/// 上段=水道メーター№、下段=電気メーター№(現場の指示書の表記順に合わせる)。
class MeterInfoBox extends StatelessWidget {
  final String waterMeterNo;
  final String electricMeterNo;
  final double scale; // 文字・枠の大きさを調整する係数(通常は1.0)

  const MeterInfoBox({
    super.key,
    required this.waterMeterNo,
    required this.electricMeterNo,
    this.scale = 1.0,
  });

  @override
  Widget build(BuildContext context) {
    final fontSize = 11.0 * scale;
    final padH = 8.0 * scale;
    final padV = 5.0 * scale;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: padH, vertical: padV),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(4 * scale),
        border: Border.all(color: const Color(0xFFE53935), width: 1.5 * scale),
        boxShadow: const [
          BoxShadow(color: Colors.black38, blurRadius: 2, offset: Offset(0, 1)),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _row('水道メータ№', waterMeterNo, fontSize),
          SizedBox(height: 2 * scale),
          _row('電気メータ№', electricMeterNo, fontSize),
        ],
      ),
    );
  }

  Widget _row(String label, String value, double fontSize) {
    return Text(
      '$label $value',
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.bold,
        color: Colors.black87,
      ),
      softWrap: false,
    );
  }
}
