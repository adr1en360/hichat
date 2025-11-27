import React from 'react';
import { View, Text, FlatList, StyleSheet } from 'react-native';
import { useChatStore } from '../store/useChatStore';
import { BitchatPeer } from '../models/BitchatPeer';

export const PeerListScreen = () => {
    const { peers } = useChatStore();

    const renderItem = ({ item }: { item: BitchatPeer }) => (
        <View style={styles.item}>
            <Text style={styles.icon}>{item.statusIcon}</Text>
            <View>
                <Text style={styles.name}>{item.displayName}</Text>
                <Text style={styles.status}>{item.connectionState}</Text>
            </View>
        </View>
    );

    return (
        <View style={styles.container}>
            {peers.length === 0 ? (
                <View style={styles.empty}>
                    <Text>No peers discovered yet.</Text>
                    <Text>Searching Bluetooth Mesh...</Text>
                </View>
            ) : (
                <FlatList
                    data={peers}
                    renderItem={renderItem}
                    keyExtractor={item => item.peerID}
                />
            )}
        </View>
    );
};

const styles = StyleSheet.create({
    container: {
        flex: 1,
        backgroundColor: '#fff',
    },
    item: {
        flexDirection: 'row',
        padding: 15,
        borderBottomWidth: 1,
        borderBottomColor: '#eee',
        alignItems: 'center',
    },
    icon: {
        fontSize: 24,
        marginRight: 15,
    },
    name: {
        fontSize: 16,
        fontWeight: 'bold',
    },
    status: {
        fontSize: 12,
        color: '#888',
    },
    empty: {
        flex: 1,
        justifyContent: 'center',
        alignItems: 'center',
    },
});
