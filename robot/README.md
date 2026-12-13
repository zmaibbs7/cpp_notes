# 机器人工程知识库（Robot）

> [返回仓库总目录](../README.md)
>
> 本目录聚焦**工业级机器人与 ROS 2 工程研发**，采用“**底层原理 × 实战工具 × 通信中间件**”多轨并行的组织方式：既能自底向上吃透通信栈与运行机制，也能在日常开发与真机联调中快速检索命令、配置与排障手段，并为量产设备的零拷贝通信架构选型提供依据。

---

## 目录导航

| 模块 | 核心定位 | 适合场景 |
| :--- | :--- | :--- |
| **[ros/](ros/README.md)** | **ROS 2 架构设计与核心机制**（6 层架构深潜） | 理解 `rclcpp`/`rcl`/`rmw`/DDS/Zenoh 原理、QoS、Executor 并发调度、零拷贝与 `.dsv` 构建加载机制。 |
| **[ros-tools/](ros-tools/README.md)** | **ROS 2 与机器人行业工具实战手册**（7 大工具域） | 日常命令行参数速查、数据录播（MCAP）、可视化（RViz2/Foxglove/PlotJuggler）、TF2/URDF 调试、网络/性能排障与真机生态工具。 |
| **[iceoryx/](iceoryx/README.md)** | **iceoryx2 零拷贝通信与量产混合架构** | 理解共享内存零拷贝原理与四大通信模式，在嵌入式消费机器人上落地“数据面 iceoryx2 + 控制面 ROS 2”双栈架构与资源规划。 |

```mermaid
flowchart LR
    Robot["robot/ 机器人工程知识库"]
    Robot --> ROS["ros/<br/>架构原理与核心机制<br/>(Why & How it works)"]
    Robot --> Tools["ros-tools/<br/>工程工具与排障实战<br/>(How to debug & operate)"]
    Robot --> Iceoryx["iceoryx/<br/>零拷贝通信与量产架构<br/>(Zero-copy & hybrid stack)"]
    ROS <-->|"底层机制 ↔ 现场工具互链"| Tools
    Iceoryx -.->|"通信栈与零拷贝机制互链"| ROS
```
