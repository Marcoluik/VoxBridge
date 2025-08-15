//
//  VoxBridgeApp.swift
//  VoxBridge
//
//  Created by Marco Kotzebue on 11/08/2025.
//

// Main entry point

import SwiftUI
import FirebaseCore
import FirebaseAuth
import FirebaseStorage
import FirebaseMessaging
import UserNotifications
import FirebaseFirestore


let ENABLE_PUSH_NOTIFICATIONS = false

class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate, MessagingDelegate {
  func application(_ application: UIApplication,
                   didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil) -> Bool {
    // Ensure FCM auto-init is OFF before Firebase is configured
    if !ENABLE_PUSH_NOTIFICATIONS {
      UserDefaults.standard.set(false, forKey: "com.firebase.messaging.auto_init_enabled")
      UserDefaults.standard.synchronize()
      // Reduce Firebase logs to errors to avoid informational Messaging logs when disabled
      FirebaseConfiguration.shared.setLoggerLevel(.error)
    }

    FirebaseApp.configure()

    // Prefer fresh reads from server to avoid local cache staleness during development
    let fsSettings = FirestoreSettings()
    fsSettings.cacheSettings = PersistentCacheSettings(sizeBytes: 1048576) // 1 MB
    Firestore.firestore().settings = fsSettings
    
    if ENABLE_PUSH_NOTIFICATIONS {
      // Push notifications setup
      UNUserNotificationCenter.current().delegate = self
      UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, error in
        print("[Notifications] Authorization granted: \(granted), error: \(String(describing: error))")
        if granted {
          DispatchQueue.main.async {
            print("[Notifications] Calling registerForRemoteNotifications()")
            UIApplication.shared.registerForRemoteNotifications()
          }
        } else {
          print("[Notifications] Authorization not granted. Remote notifications will not be registered.")
        }
      }
      Messaging.messaging().delegate = self
    } else {
      // Prevent FCM from attempting to fetch a token (runtime)
      Messaging.messaging().isAutoInitEnabled = false
    }
    
    return true
  }

  func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
    guard ENABLE_PUSH_NOTIFICATIONS else { return }
    let tokenString = deviceToken.map { String(format: "%02.2hhx", $0) }.joined()
    print("[APNs] didRegisterForRemoteNotifications, device token: \(tokenString)")
    Messaging.messaging().apnsToken = deviceToken
    print("[FCM] Set Messaging.apnsToken. Waiting for FCM registration token callback...")
  }

  func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
    guard ENABLE_PUSH_NOTIFICATIONS else { return }
    print("[APNs] Failed to register for remote notifications: \(error.localizedDescription)")
  }

  func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
    guard ENABLE_PUSH_NOTIFICATIONS else { return }
    print("[FCM] didReceiveRegistrationToken: \(String(describing: fcmToken))")
    guard let token = fcmToken, let uid = Auth.auth().currentUser?.uid else { return }
    // Store token as a subdocument for multi-device support
    let db = Firestore.firestore()
    db.collection("users").document(uid).collection("fcmTokens").document(token).setData([
      "createdAt": FieldValue.serverTimestamp()
    ], merge: true)
  }

  // Foreground notification handling
  func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
    completionHandler([.banner, .sound, .badge])
  }
}

@main
struct VoxBridgeApp: App {
    // register app delegate for Firebase setup
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
