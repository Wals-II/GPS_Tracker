/// Clés et configuration de services externes.
///
/// La clé TomTom est une clé **client** : elle est embarquée dans l'app et
/// donc extractible du bundle (c'est le cas de toute clé client). À
/// **restreindre par domaine/referrer** dans le tableau de bord TomTom pour
/// éviter l'usage par un tiers.
library;

const String kTomTomKey = 'bqGBxw0cGzM9HeHs3RWN9mvJbwbf5Ra6';

bool get hasTomTomKey => kTomTomKey.isNotEmpty;
