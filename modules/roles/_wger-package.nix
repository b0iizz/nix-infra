# wger 2.7 (workout, nutrition and weight tracker), built from its source:
# nixpkgs has no wger. Used by modules/roles/wger.nix through `callPackage`; the
# leading underscore keeps the file out of the module tree.
#
# Like the project's own Docker image (extras/docker/production), the result is
# the source tree and not a wheel, because the settings (`settings/main.py`)
# live beside the `wger` package and read `node_modules` while collecting the
# static files:
#
#   $out/share/wger   source tree: run `python manage.py ...` in it, with
#                     DJANGO_SETTINGS_MODULE=settings.main
#   $out/static       `collectstatic` output, to be served by a web server;
#                     set DJANGO_STATIC_ROOT to this path at run time too (the
#                     manifest of hashed file names is in it)
#   passthru.python   the interpreter with every dependency
#
# Not in the environment, because nothing imports them: Celery's Redis
# transport, the S3 client of django-storages, flower, faker.
#
# ponytail: Django is nixpkgs' (5.2) and not the 6.0 that pyproject.toml asks
# for, so no Python package has to be rebuilt; the version pins are lifted
# below. The VM test of modules/roles/wger.nix is what shows if wger needs 6.
{
  lib,
  stdenv,
  fetchFromGitHub,
  fetchurl,
  fetchNpmDeps,
  npmHooks,
  nodejs,
  dart-sass,
  gettext,
  python3,
  autoPatchelfHook,
}:
let
  ps = python3.pkgs;

  version = "2.7";

  # Small packages from PyPI that nixpkgs lacks. `doCheck = false`: their tests
  # need a Django project around them.
  pure =
    {
      pname,
      version,
      url,
      hash,
      build-system ? [ ps.setuptools ],
      dependencies ? [ ],
    }:
    ps.buildPythonPackage {
      inherit
        pname
        version
        build-system
        dependencies
        ;
      pyproject = true;
      src = fetchurl { inherit url hash; };
      doCheck = false;
    };

  actstream = pure {
    pname = "django-activity-stream";
    version = "2.0.0";
    url = "https://files.pythonhosted.org/packages/ff/38/6e3effa1633930183f027d5b89392fef159a6aa45fe9b50b6fdb46bc0ba2/django-activity-stream-2.0.0.tar.gz";
    hash = "sha256-M6RnupuamWnL7Xay/WXpShmSjkjw7CsuW7GFUXcDbtI=";
    dependencies = [ ps.django ];
  };

  breadcrumbs = pure {
    pname = "django-bootstrap-breadcrumbs2";
    version = "1.0.0";
    url = "https://files.pythonhosted.org/packages/04/f9/b7b887bf7c46a4f373d6eead5f6ac5bedcb50e48d1e4ada4bb8d3d583441/django-bootstrap-breadcrumbs2-1.0.0.tar.gz";
    hash = "sha256-E88Ze05A6dFXi3IWaOUxYQyltplVZ2eS7pQC4B78Hq0=";
    dependencies = [ ps.django ];
  };

  recaptcha = pure {
    pname = "django-recaptcha";
    version = "4.1.0";
    url = "https://files.pythonhosted.org/packages/bd/a2/480cd2df8031c30afe0d67b0a5e6299ced20f2e65135a3c160c4031d7052/django_recaptcha-4.1.0.tar.gz";
    hash = "sha256-cwl7lYcz9ltynU5GMMUfwr8UespvAmAX0YiY38JctMU=";
    dependencies = [ ps.django ];
  };

  sortedm2m = pure {
    pname = "django-sortedm2m";
    version = "4.1.0";
    url = "https://files.pythonhosted.org/packages/b0/17/dd478f4efd0e70055be584073a98cf8d4ed7db0442a352177473a6034d96/django_sortedm2m-4.1.0.tar.gz";
    hash = "sha256-9dCvzKGcoslo9sjsZBTfgPBGe9kb+ssOcb2P2BXlR04=";
    dependencies = [ ps.django ];
  };

  openfoodfacts = pure {
    pname = "openfoodfacts";
    version = "5.4.1";
    url = "https://files.pythonhosted.org/packages/ae/9f/31e4d2d396dbb3ffb2a9e9fd9d2b03c13ad064621a3e19a26b7ed9ec434d/openfoodfacts-5.4.1.tar.gz";
    hash = "sha256-oI5GDaZMINs44G6G2Wg7/CwHKFrQh7lgE855TVe68/I=";
    dependencies = [
      ps.requests
      ps.pydantic
      ps.tqdm
      ps.pillow
    ];
  };

  # Rust, published as wheels only (it carries the language models, 170 MB).
  # ponytail: the prebuilt wheel for CPython 3.14 on x86_64; on another Python
  # or architecture the hash and URL have to change.
  lingua = ps.buildPythonPackage {
    pname = "lingua-language-detector";
    version = "2.2.0";
    format = "wheel";
    src = fetchurl {
      url = "https://files.pythonhosted.org/packages/58/0f/6dcd9de6f5257ea736693ea92b354dac0073466a1ed32ef1f9873cc4cafe/lingua_language_detector-2.2.0-cp314-cp314-manylinux_2_17_x86_64.manylinux2014_x86_64.whl";
      hash = "sha256-g7rcN3sNB/NJdT7D01zxrXSvs60Nzj7mciQNQ3cFhys=";
    };
    nativeBuildInputs = [ autoPatchelfHook ];
    buildInputs = [ stdenv.cc.cc.lib ];
    doCheck = false;
  };

  python = python3.withPackages (
    _:
    [
      actstream
      breadcrumbs
      recaptcha
      sortedm2m
      openfoodfacts
      lingua
    ]
    ++ (with ps; [
      celery
      crispy-bootstrap5
      django
      argon2-cffi
      django-allauth
      django-axes
      django-ipware
      django-cors-headers
      django-crispy-forms
      django-environ
      django-filter
      django-formtools
      django-prometheus
      django-simple-history
      django-storages
      djangorestframework
      djangorestframework-simplejwt
      drf-spectacular
      drf-spectacular-sidecar
      easy-thumbnails
      fontawesomefree
      gunicorn
      icalendar
      invoke
      jsonschema
      markdownify
      markdown-it-py
      nh3
      pillow
      psycopg
      pyjwt
      cryptography
      qrcode
      fido2
      oauthlib
      reportlab
      requests
      tqdm
      tzdata
    ])
  );
in
stdenv.mkDerivation (finalAttrs: {
  pname = "wger";
  inherit version;

  src = fetchFromGitHub {
    owner = "wger-project";
    repo = "wger";
    tag = version;
    hash = "sha256-fbCeCTvWO+1ljd98icWSfJj9QfIub5WbvmatBJCFvQs=";
  };

  npmDeps = fetchNpmDeps {
    inherit (finalAttrs) src;
    hash = "sha256-zy8I86KscBshpUR5NX4D7LCjZxFhlGXW7671LmqE4+0=";
  };

  nativeBuildInputs = [
    nodejs
    npmHooks.npmConfigHook
    dart-sass
    gettext
    python
  ];

  dontNpmBuild = true;

  buildPhase = ''
    runHook preBuild
    # `npm run build:css:sass` of the Docker build
    sass wger/core/static/scss/main.scss wger/core/static/bootstrap-compiled.css
    (cd wger && env -u DJANGO_SETTINGS_MODULE django-admin compilemessages)
    # The Docker build does the same: the browser gets the react-components
    # package alone, which is bundled, and not the 140k files of its
    # development dependencies
    cp -r node_modules/@wger-project/react-components $TMPDIR/react-components
    npm prune --omit=dev --offline
    mkdir -p node_modules/@wger-project
    cp -r $TMPDIR/react-components node_modules/@wger-project/react-components
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share
    cp -r . $out/share/wger
    # collectstatic loads the settings, which want a database setting
    (
      cd $out/share/wger
      export PYTHONPATH=$PWD DJANGO_SETTINGS_MODULE=settings.main \
        DJANGO_DB_ENGINE=django.db.backends.sqlite3 DJANGO_DB_DATABASE=/dev/null \
        DJANGO_STATIC_ROOT=$out/static
      python manage.py collectstatic --no-input
      # only collectstatic reads these
      rm -rf node_modules
    )
    runHook postInstall
  '';

  passthru = { inherit python; };

  meta = {
    description = "Self hosted workout, nutrition and weight tracker";
    homepage = "https://wger.de";
    license = lib.licenses.agpl3Plus;
    platforms = [ "x86_64-linux" ];
  };
})
