require 'yaml'
pubspec = YAML.load_file('../pubspec.yaml')

Pod::Spec.new do |s|
  s.cocoapods_version   = '>= 1.10.0'
  s.name                = pubspec['name']
  s.version             = pubspec['version']
  s.summary             = pubspec['description']
  s.description         = pubspec['description']
  s.homepage            = pubspec['homepage']

  s.license             = { :file => '../LICENSE' }
  s.author              = { 'CyJay' => 'https://github.com/fluttercandies/background_geolocation' }
  s.source              = { :path => '.' }
  s.source_files        = 'background_geolocation/Sources/background_geolocation/**/*.{h,m}'
  s.public_header_files = 'background_geolocation/Sources/background_geolocation/include/**/*.h'
  s.dependency 'Flutter'

  s.frameworks          = 'CoreLocation', 'CoreMotion', 'Network', 'UserNotifications', 'UIKit'
  s.libraries           = 'sqlite3', 'z'
  s.static_framework    = true
  s.resource_bundles    = { 'BackgroundGeolocationPrivacy' => ['background_geolocation/Sources/background_geolocation/PrivacyInfo.xcprivacy'] }
  s.ios.deployment_target = '15.0'
end
