#!/usr/bin/env ruby
require 'xcodeproj'
require 'fileutils'

root = File.expand_path('..', __dir__)
project_path = File.join(root, 'Harbor.xcodeproj')
resolved_path = File.join(project_path, 'project.xcworkspace/xcshareddata/swiftpm/Package.resolved')
resolved = File.binread(resolved_path) if File.exist?(resolved_path)
FileUtils.rm_rf(project_path) if File.exist?(project_path)
project = Xcodeproj::Project.new(project_path)
project.root_object.attributes['LastUpgradeCheck'] = '2720'
app = project.new_target(:application, 'Harbor', :ios, '26.4')
tests = project.new_target(:ui_test_bundle, 'HarborUITests', :ios, '26.4')
tests.add_dependency(app)
project.add_build_configuration('CarPlay', :debug)
app.add_build_configuration('CarPlay', :debug)
tests.add_build_configuration('CarPlay', :debug)
project.add_build_configuration('CarPlayRelease', :release)
app.add_build_configuration('CarPlayRelease', :release)
tests.add_build_configuration('CarPlayRelease', :release)

project.build_configurations.each do |config|
  config.build_settings['SWIFT_VERSION'] = '5.0'
  config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '26.4'
end
app.build_configurations.each do |config|
  config.build_settings.merge!({
    'PRODUCT_BUNDLE_IDENTIFIER' => 'com.erhan.harboriptv',
    'PRODUCT_NAME' => 'Harbor',
    'INFOPLIST_FILE' => 'App/Info.plist',
    'CODE_SIGN_STYLE' => 'Automatic',
    'CODE_SIGN_ENTITLEMENTS' => 'App/Harbor.entitlements',
    'TARGETED_DEVICE_FAMILY' => '1,2',
    'MARKETING_VERSION' => '0.1.0',
    'CURRENT_PROJECT_VERSION' => '1',
    'SWIFT_EMIT_LOC_STRINGS' => 'NO',
    'SWIFT_OBJC_BRIDGING_HEADER' => 'App/Harbor-Bridging-Header.h',
    'ENABLE_USER_SCRIPT_SANDBOXING' => 'YES',
    'SUPPORTS_MACCATALYST' => 'NO',
    'SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD' => 'NO',
    'LD_RUNPATH_SEARCH_PATHS' => '$(inherited) @executable_path/Frameworks',
    'CLANG_ENABLE_MODULES' => 'YES',
    'CLANG_ENABLE_OBJC_ARC' => 'YES'
  })
end
app.build_configurations.find { |c| c.name == 'CarPlay' }.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'App/HarborCarPlay.entitlements'
app.build_configurations.find { |c| c.name == 'CarPlay' }.build_settings['INFOPLIST_FILE'] = 'App/CarPlay/Info.plist'
app.build_configurations.find { |c| c.name == 'CarPlay' }.build_settings['SWIFT_ACTIVE_COMPILATION_CONDITIONS'] = '$(inherited) DEBUG HARBOR_CARPLAY'
app.build_configurations.find { |c| c.name == 'CarPlayRelease' }.build_settings.merge!({
  'CODE_SIGN_ENTITLEMENTS' => 'App/HarborCarPlay.entitlements',
  'INFOPLIST_FILE' => 'App/CarPlay/Info.plist',
  'SWIFT_ACTIVE_COMPILATION_CONDITIONS' => '$(inherited) HARBOR_CARPLAY'
})
app.build_configurations.each { |c| c.build_settings['ASSETCATALOG_COMPILER_APPICON_NAME'] = 'AppIcon' }
project.root_object.attributes['TargetAttributes'] ||= {}
project.root_object.attributes['TargetAttributes'][app.uuid] ||= {}
project.root_object.attributes['TargetAttributes'][app.uuid]['SystemCapabilities'] ||= {}
project.root_object.attributes['TargetAttributes'][app.uuid]['SystemCapabilities']['com.apple.InAppPurchase'] = { 'enabled' => 1 }
tests.build_configurations.each do |config|
  config.build_settings.merge!({
    'PRODUCT_BUNDLE_IDENTIFIER' => 'com.erhan.harboriptv.uitests',
    'GENERATE_INFOPLIST_FILE' => 'YES',
    'CODE_SIGN_STYLE' => 'Automatic',
    'TARGETED_DEVICE_FAMILY' => '1,2',
    'TEST_TARGET_NAME' => 'Harbor',
    'SWIFT_VERSION' => '5.0'
  })
end

sources = project.main_group.new_group('App', 'App')
Dir.glob(File.join(root, 'App/**/*.{swift,m}')).sort.each do |path|
  app.add_file_references([sources.new_file(path.delete_prefix(root + '/App/'))])
end
resources = sources.new_group('Resources', 'Resources')
app.resources_build_phase.add_file_reference(sources.new_file('Assets.xcassets'))
icon = sources.new_file('AppIcon.icon')
icon.last_known_file_type = 'folder.iconcomposer.icon'
app.resources_build_phase.add_file_reference(icon)
strings = resources.new_variant_group('Localizable.strings')
languages = Dir.glob(File.join(root, 'App/Resources/*.lproj/Localizable.strings')).map { |path| File.basename(File.dirname(path), '.lproj') }.sort
languages.each do |language|
  ref = strings.new_file("#{language}.lproj/Localizable.strings")
  ref.name = language
end
app.resources_build_phase.add_file_reference(strings)
info_strings = resources.new_variant_group('InfoPlist.strings')
languages.each do |language|
  ref = info_strings.new_file("#{language}.lproj/InfoPlist.strings")
  ref.name = language
end
app.resources_build_phase.add_file_reference(info_strings)
%w[VLCKit-LICENSE.txt ThirdPartyNotices.txt PrivacyInfo.xcprivacy].each do |name|
  app.resources_build_phase.add_file_reference(resources.new_file(name))
end
ui_tests = project.main_group.new_group('UITests', 'Tests/UITests')
Dir.glob(File.join(root, 'Tests/UITests/*.swift')).sort.each do |path|
  tests.add_file_references([ui_tests.new_file(File.basename(path))])
end

package = project.new(Xcodeproj::Project::Object::XCRemoteSwiftPackageReference)
package.repositoryURL = 'https://github.com/tylerjonesio/vlckit-spm'
package.requirement = { 'kind' => 'exactVersion', 'version' => '3.6.0' }
project.root_object.package_references << package
product = project.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
product.package = package
product.product_name = 'VLCKitSPM'
app.package_product_dependencies << product
build_file = project.new(Xcodeproj::Project::Object::PBXBuildFile)
build_file.product_ref = product
app.frameworks_build_phase.files << build_file

revenuecat = project.new(Xcodeproj::Project::Object::XCRemoteSwiftPackageReference)
revenuecat.repositoryURL = 'https://github.com/RevenueCat/purchases-ios.git'
revenuecat.requirement = { 'kind' => 'exactVersion', 'version' => '5.105.0' }
project.root_object.package_references << revenuecat
%w[RevenueCat RevenueCatUI].each do |name|
  dependency = project.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
  dependency.package = revenuecat
  dependency.product_name = name
  app.package_product_dependencies << dependency
  linkage = project.new(Xcodeproj::Project::Object::PBXBuildFile)
  linkage.product_ref = dependency
  app.frameworks_build_phase.files << linkage
end
subscription_strings = resources.new_variant_group('Subscriptions.strings')
Dir.glob(File.join(root, 'App/Resources/*.lproj/Subscriptions.strings')).sort.each do |path|
  language = File.basename(File.dirname(path), '.lproj')
  ref = subscription_strings.new_file("#{language}.lproj/Subscriptions.strings")
  ref.name = language
end
app.resources_build_phase.add_file_reference(subscription_strings)
app.resources_build_phase.add_file_reference(resources.new_file('RevenueCat-LICENSE.txt'))

scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(app)
scheme.set_launch_target(app)
scheme.add_test_target(tests)
scheme.save_as(project_path, 'Harbor', true)
car_scheme = Xcodeproj::XCScheme.new
car_scheme.add_build_target(app)
car_scheme.set_launch_target(app)
car_scheme.launch_action.build_configuration = 'CarPlay'
car_scheme.profile_action.build_configuration = 'CarPlayRelease'
car_scheme.archive_action.build_configuration = 'CarPlayRelease'
car_scheme.save_as(project_path, 'HarborCarPlay', true)
project.root_object.known_regions = (languages + subscription_strings.children.map(&:name) + ['Base']).uniq
project.save
if resolved
  FileUtils.mkdir_p(File.dirname(resolved_path))
  File.binwrite(resolved_path, resolved)
end
puts "Generated #{project_path}"
