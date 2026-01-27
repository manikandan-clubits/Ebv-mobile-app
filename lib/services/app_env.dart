enum Environment { dev, prod }

class AppEnv {
  static late Environment _env;

  static void setEnvironment(Environment env) {
    _env = env;
  }

  static String get baseUrl {
    switch (_env) {
      case Environment.dev:
        return "https://dev-ebv-backend-ffafgsdhg8chbvcy.southindia-01.azurewebsites.net";
      case Environment.prod:
        return "https://ebv-backend-prod-djd7ehhue7fbc7ff.centralus-01.azurewebsites.net";
    }
  }
}
