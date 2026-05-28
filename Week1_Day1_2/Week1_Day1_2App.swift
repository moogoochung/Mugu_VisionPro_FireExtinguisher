//
//  Week1_Day1_2App.swift
//  Week1_Day1_2
//
//  Created by 정무구 on 5/21/26.
//

import SwiftUI

@main
struct Week1_Day1_2App: App {
    var body: some Scene {
        WindowGroup {                              // 시작 창 ('창 줘' 요청 충족)
            LaunchView()
        }
        ImmersiveSpace(id: "ExtinguisherSpace") {  // 들어갈 공간
            ImmersiveView()
        }
    }
}
